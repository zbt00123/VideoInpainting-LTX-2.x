#!/usr/bin/env python3
"""Download ComfyUI workflow models with automatic route selection."""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import shutil
import ssl
import sys
import threading
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlparse


BLOCK_SIZE = 16 * 1024 * 1024
READ_SIZE = 256 * 1024
DEFAULT_WORKERS = 8
PROBE_BYTES = 512 * 1024
PROBE_SECONDS = 8.0
PRINT_SECONDS = 10.0
USER_AGENT = "VideoRemoval-FirstRun/1.0"


def emit(message: str) -> None:
    print(message, flush=True)


def fmt_size(value: float) -> str:
    return f"{value / 1048576:.1f} MB"


def fmt_seconds(value: float) -> str:
    value = max(0, int(value))
    hours, remainder = divmod(value, 3600)
    minutes, seconds = divmod(remainder, 60)
    if hours:
        return f"{hours}h{minutes:02d}m"
    if minutes:
        return f"{minutes}m{seconds:02d}s"
    return f"{seconds}s"


@dataclass(frozen=True)
class Route:
    source: str
    network: str
    url: str
    use_proxy: bool
    speed: float = 0.0


def has_system_proxy() -> bool:
    proxies = urllib.request.getproxies()
    return any(proxies.get(key) for key in ("http", "https", "all"))


def build_opener(use_proxy: bool) -> urllib.request.OpenerDirector:
    proxy = urllib.request.ProxyHandler() if use_proxy else urllib.request.ProxyHandler({})
    return urllib.request.build_opener(proxy, urllib.request.HTTPSHandler(context=ssl.create_default_context()))


def request_headers(url: str, token: str, extra: dict[str, str] | None = None) -> dict[str, str]:
    headers = {"User-Agent": USER_AGENT, "Accept-Encoding": "identity"}
    if token and urlparse(url).hostname == "huggingface.co":
        headers["Authorization"] = f"Bearer {token}"
    if extra:
        headers.update(extra)
    return headers


def probe_route(route: Route, token: str) -> tuple[float | None, str]:
    opener = build_opener(route.use_proxy)
    headers = request_headers(route.url, token, {"Range": f"bytes=0-{PROBE_BYTES - 1}"})
    request = urllib.request.Request(route.url, headers=headers)
    started = time.perf_counter()
    try:
        with opener.open(request, timeout=PROBE_SECONDS) as response:
            status = getattr(response, "status", response.getcode())
            if status != 206:
                return None, f"HTTP {status}"
            received = 0
            while received < PROBE_BYTES:
                chunk = response.read(min(65536, PROBE_BYTES - received))
                if not chunk:
                    break
                received += len(chunk)
                if time.perf_counter() - started >= PROBE_SECONDS:
                    break
            elapsed = max(time.perf_counter() - started, 0.001)
            if received <= 0:
                return None, "空响应"
            return received / elapsed, ""
    except urllib.error.HTTPError as exc:
        return None, f"HTTP {exc.code}"
    except Exception as exc:
        return None, str(exc) or type(exc).__name__


def choose_routes(item: dict) -> list[Route]:
    token = os.environ.get("HF_TOKEN", "").strip()
    system_proxy = has_system_proxy()
    network_modes = [("系统代理/VPN", True), ("绕过代理直连", False)] if system_proxy else [("直连", False)]
    sources = [("官方", "official_url"), ("镜像", "mirror_url")]
    routes = [
        Route(source, network, item[key], use_proxy)
        for source, key in sources
        for network, use_proxy in network_modes
        if item.get(key)
    ]
    emit(f"[网络] 检测到系统代理，将同时测试代理和直连线路。" if system_proxy else "[网络] 未检测到系统代理，测试官方和镜像直连线路。")
    measured: list[Route] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(routes)) as pool:
        futures = {pool.submit(probe_route, route, token): route for route in routes}
        for future in concurrent.futures.as_completed(futures):
            route = futures[future]
            speed, error = future.result()
            if speed is None:
                emit(f"[测速] {item['name']} / {route.source} / {route.network}：失败（{error}）")
                continue
            route = Route(route.source, route.network, route.url, route.use_proxy, speed)
            measured.append(route)
            emit(f"[测速] {item['name']} / {route.source} / {route.network}：{fmt_size(speed)}/s")
    if not measured:
        raise RuntimeError("官方和镜像线路均不可用，请检查网络、代理或版权仓库访问权限")
    measured.sort(key=lambda route: route.speed, reverse=True)
    best = measured[0]
    emit(f"[线路] {item['name']}：选用{best.source} + {best.network}（{fmt_size(best.speed)}/s）")
    return measured


def save_state(path: Path, size: int, base: int, block_size: int, done: set[int]) -> None:
    payload = {
        "version": 1,
        "size": size,
        "base": base,
        "block_size": block_size,
        "done": sorted(done),
    }
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(payload, separators=(",", ":")), encoding="utf-8")
    os.replace(temporary, path)


def load_state(path: Path, part: Path, size: int) -> tuple[int, int, set[int]] | None:
    if not path.exists():
        return None
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
        if payload.get("version") != 1 or int(payload["size"]) != size:
            raise ValueError("state version or size mismatch")
        base = int(payload["base"])
        block_size = int(payload["block_size"])
        done = {int(value) for value in payload["done"]}
        if base < 0 or base > size or block_size <= 0:
            raise ValueError("invalid state values")
        total_blocks = (size - base + block_size - 1) // block_size
        if any(index < 0 or index >= total_blocks for index in done):
            raise ValueError("invalid block index")
        if not part.exists() or part.stat().st_size < base:
            raise ValueError("partial file is missing")
        return base, block_size, done
    except Exception:
        emit(f"[提示] {part.name} 的续传状态损坏，将重新下载。")
        for stale in (path, part):
            try:
                stale.unlink()
            except FileNotFoundError:
                pass
        return None


def download_block(
    part: Path,
    index: int,
    offset: int,
    length: int,
    routes: list[Route],
    token: str,
    progress: dict[int, int],
    lock: threading.Lock,
    stop: threading.Event,
) -> int:
    end = offset + length - 1
    last_error: Exception | None = None
    with open(part, "r+b", buffering=0) as handle:
        for route in routes:
            opener = build_opener(route.use_proxy)
            for attempt in range(2):
                if stop.is_set():
                    raise RuntimeError("download cancelled")
                with lock:
                    progress[index] = 0
                try:
                    headers = request_headers(route.url, token, {"Range": f"bytes={offset}-{end}"})
                    request = urllib.request.Request(route.url, headers=headers)
                    with opener.open(request, timeout=60) as response:
                        status = getattr(response, "status", response.getcode())
                        if status != 206:
                            raise RuntimeError(f"服务器未返回分段响应（HTTP {status}）")
                        written = 0
                        while written < length:
                            if stop.is_set():
                                raise RuntimeError("download cancelled")
                            chunk = response.read(min(READ_SIZE, length - written))
                            if not chunk:
                                raise RuntimeError("连接提前结束")
                            handle.seek(offset + written)
                            handle.write(chunk)
                            written += len(chunk)
                            with lock:
                                progress[index] = written
                        return index
                except Exception as exc:
                    last_error = exc
                    if attempt == 0 and isinstance(exc, urllib.error.HTTPError) and exc.code in (401, 403, 404):
                        break
                    time.sleep(1 + attempt)
    raise RuntimeError(f"分块 {index} 下载失败：{last_error}")


def download_model(item: dict, routes: list[Route], workers: int) -> None:
    destination = Path(item["dest"])
    part = Path(str(destination) + ".part")
    state_path = Path(str(part) + ".state.json")
    expected = int(item["size"])
    destination.parent.mkdir(parents=True, exist_ok=True)

    if destination.exists() and destination.stat().st_size == expected:
        emit(f"[跳过] {item['name']} 已完整存在。")
        return

    if part.exists() and part.stat().st_size == expected and not state_path.exists():
        os.replace(part, destination)
        emit(f"[完成] {item['name']} 续传文件大小正确，已保存到目标位置。")
        return

    state = load_state(state_path, part, expected)
    if state is not None:
        base, block_size, done = state
    else:
        base, block_size, done = 0, BLOCK_SIZE, set()
        if part.exists():
            current = part.stat().st_size
            if current > expected:
                emit(f"[提示] {item['name']} 的 .part 超过预期大小，将重新下载。")
                part.unlink()
                current = 0
            base = current

    total_blocks = (expected - base + block_size - 1) // block_size
    pending = [index for index in range(total_blocks) if index not in done]
    if not pending:
        save_state(state_path, expected, base, block_size, done)
        if part.stat().st_size != expected:
            with open(part, "r+b") as handle:
                handle.truncate(expected)
        os.replace(part, destination)
        try:
            state_path.unlink()
        except FileNotFoundError:
            pass
        emit(f"[完成] {item['name']} 已就绪。")
        return

    if not part.exists():
        part.touch()
    if part.stat().st_size < expected:
        free = shutil.disk_usage(destination.parent).free
        required = expected - part.stat().st_size
        if free < required:
            raise RuntimeError(f"磁盘空间不足：还需要 {fmt_size(required)}")

    save_state(state_path, expected, base, block_size, done)
    if part.stat().st_size != expected:
        with open(part, "r+b") as handle:
            handle.truncate(expected)

    initial_done_bytes = sum(
        min(block_size, expected - (base + index * block_size)) for index in done
    )
    started = time.perf_counter()
    progress: dict[int, int] = {}
    lock = threading.Lock()
    stop = threading.Event()
    token = os.environ.get("HF_TOKEN", "").strip()

    def reporter() -> None:
        last_print = 0.0
        last_bytes = -1
        while not stop.wait(1.0):
            with lock:
                current = sum(
                    min(block_size, expected - (base + index * block_size)) for index in done
                ) + sum(progress.values())
            elapsed = max(time.perf_counter() - started, 0.001)
            if current == last_bytes or time.perf_counter() - last_print < PRINT_SECONDS:
                continue
            last_print = time.perf_counter()
            last_bytes = current
            speed = max(0, current - initial_done_bytes) / elapsed
            remaining = (expected - base - current) / speed if speed else 0
            percent = 100.0 * (base + current) / expected
            emit(
                f"[进度] {item['name']}：{percent:5.1f}% | {fmt_size(speed)}/s | "
                f"已用 {fmt_seconds(elapsed)} | 剩余 {fmt_seconds(remaining)}"
            )

    reporter_thread = threading.Thread(target=reporter, daemon=True)
    reporter_thread.start()
    emit(f"[下载] {item['name']}：{workers} 线程，16 MB 分块，共 {total_blocks - len(done)} 个待下载块。")
    failure: Exception | None = None
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            future_map = {
                pool.submit(
                    download_block,
                    part,
                    index,
                    base + index * block_size,
                    min(block_size, expected - (base + index * block_size)),
                    routes,
                    token,
                    progress,
                    lock,
                    stop,
                ): index
                for index in pending
            }
            for future in concurrent.futures.as_completed(future_map):
                index = future_map[future]
                try:
                    future.result()
                except Exception as exc:
                    failure = exc
                    stop.set()
                    for other in future_map:
                        other.cancel()
                    break
                with lock:
                    done.add(index)
                    progress.pop(index, None)
                    save_state(state_path, expected, base, block_size, done)
    finally:
        stop.set()
        reporter_thread.join(timeout=2)

    if failure is not None or len(done) != total_blocks:
        raise failure or RuntimeError("下载未完成")

    actual = part.stat().st_size
    if actual != expected:
        raise RuntimeError(f"下载完成但文件大小不符：{actual}，应为 {expected}")
    os.replace(part, destination)
    try:
        state_path.unlink()
    except FileNotFoundError:
        pass
    emit(f"[完成] {item['name']} 下载完成。")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", required=True)
    parser.add_argument("--workers", type=int, default=DEFAULT_WORKERS)
    parser.add_argument("--probe-only", action="store_true")
    args = parser.parse_args()
    workers = max(1, min(16, args.workers))
    try:
        items = json.loads(Path(args.manifest).read_text(encoding="utf-8-sig"))
        if isinstance(items, dict):
            items = [items]
    except Exception as exc:
        emit(f"[失败] 无法读取下载清单：{exc}")
        return 1

    failed = 0
    emit(f"[开始] 待下载模型 {len(items)} 个，线程数 {workers}。")
    for index, item in enumerate(items, 1):
        emit(f"[任务] {index}/{len(items)}：{item['name']}")
        try:
            destination = Path(item["dest"])
            part = Path(str(destination) + ".part")
            expected = int(item["size"])
            if args.probe_only:
                choose_routes(item)
                continue
            if destination.exists() and destination.stat().st_size == expected:
                emit(f"[跳过] {item['name']} 已完整存在。")
                continue
            if part.exists() and part.stat().st_size == expected and not Path(str(part) + ".state.json").exists():
                os.replace(part, destination)
                emit(f"[完成] {item['name']} 续传文件大小正确，已保存到目标位置。")
                continue
            routes = choose_routes(item)
            download_model(item, routes, workers)
        except Exception as exc:
            failed += 1
            emit(f"[失败] {item['name']}：{exc}")
            emit(f"[续传] {item['name']} 已完成的进度会保留，重新运行自动下载即可继续。")
    if failed:
        emit(f"[结束] 有 {failed} 个模型下载失败，请检查网络后重试。")
        return 1
    emit("[结束] 所有模型均已就绪。")
    return 0


if __name__ == "__main__":
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace", line_buffering=True)
    except Exception:
        pass
    raise SystemExit(main())
