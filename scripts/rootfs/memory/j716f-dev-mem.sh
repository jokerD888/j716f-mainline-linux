# TB-J716F 6 GiB RAM development memory & SM8250 Cortex-A77 build guardrails
case " ${NODE_OPTIONS:-} " in
  *"--max-old-space-size="*) ;;
  *) export NODE_OPTIONS="${NODE_OPTIONS:+${NODE_OPTIONS} }--max-old-space-size=2048" ;;
esac
: "${MAKEFLAGS:=-j4}"
export MAKEFLAGS
if [ -z "${RUSTFLAGS:-}" ]; then
  export RUSTFLAGS="-C target-cpu=native"
fi
