#!/usr/bin/env bash
# Run on the head. Based on atakann/dgx-spark-recipes, llm/hy4.1-flash-nvfp4-vllm-tp2.
# --setup stages both nodes without starting inference. Direct launch is a
# one-boot trial; model-select.sh hy41 also enables boot and watchdog recovery.
set -euo pipefail

worker=${WORKER_SSH:-169.254.54.207}
remote=(ssh -o BatchMode=yes -o ConnectTimeout=10 "$worker")
repo=atakans/Hy4.1-flash-NVFP4-Engram-FP8
model="$HOME/models/${repo#*/}"
image=vllm/vllm-openai@sha256:fce36dbf0fefea2f97cc90c9f19ca2d9acd2687044d33a7ffea31b9ddc9f0044
port=${PORT:-8888}

if [[ ${1:-} == --setup ]]; then
  "$HOME/.local/bin/hf" download "$repo" --revision d0d804950c214b287dae1505ee2bc8f235dbb08f --local-dir "$model"
  rsync -a --partial --exclude=.cache "$model" "$worker:models/"
  docker pull "$image"
fi

# Classic Docker can lose the registry digest on save/load. Run by the
# content ID resolved from the pinned manifest on the head, on both ranks.
image_id=$(docker image inspect -f '{{.Id}}' "$image")
if [[ ${1:-} == --setup ]]; then
  if ! "${remote[@]}" docker image inspect "$image_id" >/dev/null 2>&1; then
    docker save "$image_id" | "${remote[@]}" docker load
  fi
  exit 0
fi

start_rank() {
  local rank=$1 model=$2 image=$3 port=$4 ip=169.254.34.131
  local tail=(--host 0.0.0.0 --port "$port")
  if [[ $rank == 1 ]]; then ip=169.254.54.207; tail=(--headless); fi
  mkdir -p "$HOME/.cache/hy41"
  sudo -n /usr/local/sbin/spark-drop-caches
  # Engram lives in pinned host memory, which shares GB10's GPU memory pool.
  # Auto-sizing KV based on GPU utilization alone can exhaust unified memory.
  docker run -d --init --name hy41-serve --restart=no --pull=never \
    --gpus all --ipc host --network host --memory 112g \
    --device /dev/infiniband --cap-add IPC_LOCK --ulimit memlock=-1:-1 --ulimit nofile=1048576:1048576 \
    -e VLLM_HOST_IP="$ip" -e NCCL_IB_DISABLE=0 -e NCCL_IGNORE_CPU_AFFINITY=1 \
    -e NCCL_SOCKET_IFNAME=enp1s0f1np1 -e GLOO_SOCKET_IFNAME=enp1s0f1np1 \
    -e TP_SOCKET_IFNAME=enp1s0f1np1 -e NCCL_IB_HCA=rocep1s0f1,roceP2p1s0f1 \
    -e HF_HUB_OFFLINE=1 -e FLASHINFER_WORKSPACE_BASE=/cache -e MAX_JOBS=4 \
    --mount "type=bind,src=$model,dst=/model,readonly" -v "$HOME/.cache/hy41:/cache" \
    "$image" /model --served-model-name hy4.1-flash --tensor-parallel-size 2 \
    --enable-expert-parallel --dtype bfloat16 --max-model-len 262144 --max-num-seqs 4 \
    --max-num-batched-tokens 8192 --kv-cache-memory-bytes 6G --gpu-memory-utilization 0.85 \
    --speculative-config '{"num_speculative_tokens":7,"method":"dfly"}' \
    --limit-mm-per-prompt '{"image":1,"video":0}' --reasoning-parser hy_v4 \
    --tool-call-parser hy_v4 --enable-auto-tool-choice --enable-prompt-tokens-details \
    --nnodes 2 --master-addr 169.254.34.131 --master-port 29501 --node-rank "$rank" "${tail[@]}"
}

# Do not remove an existing trial on a duplicate launch.
if docker container inspect hy41-serve >/dev/null 2>&1; then
  echo 'hy41-serve already exists; use model-select.sh stop first' >&2
  exit 1
fi
"${remote[@]}" "set -eu; $(declare -f start_rank); $(printf '%q ' start_rank 1 "$model" "$image_id" "$port")"
trap '"$(dirname "$0")/stop-hy41.sh"' EXIT
start_rank 0 "$model" "$image_id" "$port"
api="http://127.0.0.1:$port"
until curl -fs --max-time 3 "$api/health" >/dev/null && \
    curl -fs --max-time 3 "$api/v1/models" | jq -e '.data[].id == "hy4.1-flash"' >/dev/null; do
  if (( SECONDS >= 1800 )) || [[ $(docker inspect -f '{{.State.Running}}' hy41-serve) != true ]] || \
     [[ $("${remote[@]}" "docker inspect -f '{{.State.Running}}' hy41-serve") != true ]]; then
    docker logs --tail 50 hy41-serve >&2
    "${remote[@]}" docker logs --tail 50 hy41-serve >&2
    exit 1
  fi
  sleep 10
done
trap - EXIT
echo "hy4.1-flash ready on :$port"
