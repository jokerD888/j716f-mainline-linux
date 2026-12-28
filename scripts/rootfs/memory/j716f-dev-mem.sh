# TB-J716F 6 GiB RAM development memory guardrails
case " ${NODE_OPTIONS:-} " in
  *"--max-old-space-size="*) ;;
  *) export NODE_OPTIONS="${NODE_OPTIONS:+${NODE_OPTIONS} }--max-old-space-size=2048" ;;
esac
: "${MAKEFLAGS:=-j4}"
export MAKEFLAGS
