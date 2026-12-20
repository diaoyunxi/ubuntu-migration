#!/usr/bin/env bash
# 交互选盘编号的行为回归测试。
#
# 用伪终端驱动 ubuntu_migration_bash.sh（交互分支要求 stdin 是 tty），
# 注入非法编号 "0"，断言脚本明确拒绝且不会因负索引静默选中最后一个盘。
# 外部命令（blkid/mount/id/...）由 tests/mocks 下的桩替换，不做真实挂载。
#
# 从项目根目录运行：bash tests/test_select_index.sh
set -euo pipefail
cd "$(dirname "$0")/.."

MOCK_DIR="$PWD/tests/mocks"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export MOCK_MOUNT_LOG="$TMP/mount.log"
: > "$MOCK_MOUNT_LOG"
export MOCK_DIR

# pty 驱动：子进程继承当前环境（含 PATH 中的桩目录）
python3 - "$TMP" <<'PY' > "$TMP/output.txt" 2>&1
import os, pty, select, sys
os.environ["PATH"] = os.environ["MOCK_DIR"] + ":" + os.environ["PATH"]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "ubuntu_migration_bash.sh"])
os.write(fd, b"0\n")
out = b""
while True:
    r, _, _ = select.select([fd], [], [], 20)
    if not r:
        break
    try:
        data = os.read(fd, 4096)
    except OSError:
        break
    if not data:
        break
    out += data
_, status = os.waitpid(pid, 0)
sys.stdout.buffer.write(out)
sys.stdout.flush()
print(f"[pty] exit_status={status}")
PY

cat "$TMP/output.txt"

grep -q "选择无效" "$TMP/output.txt" || {
    echo "错误：非法编号没有被明确拒绝"; exit 1; }

# 探测阶段对每个候选盘各挂载一次（2 次）；若 0 被当成负索引选中最后一个盘，
# 脚本会进入 [2/4] 再挂载一次，日志变成 3 行。
n=$(wc -l < "$MOCK_MOUNT_LOG")
if [ "$n" -ne 2 ]; then
    echo "错误：非法编号触发了额外挂载（mount 调用 $n 次，期望 2 次）"
    cat "$MOCK_MOUNT_LOG"
    exit 1
fi
echo "OK: 编号 0 被拒绝且未静默选中最后一个盘"
echo "PASS: 选盘编号回归测试通过"
