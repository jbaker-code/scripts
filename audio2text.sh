#!/usr/bin/env bash
#
# audio2text.sh — transcribe an audio file to a text file using whisper.cpp
#
# Author:   Claude (Anthropic)
# Designer: Jason Baker
#
# Converts an audio file to the temporary 16kHz mono WAV that whisper.cpp
# wants (via the macOS built-in afconvert), runs whisper-cpp against a chosen
# model, and writes the transcript to a .txt file. Talks you through every step
# in plain English. macOS only.

# -u: error on unset variables; -o pipefail: a pipeline fails if any stage does.
# We deliberately do NOT use -e: every risky command is checked explicitly and
# routed through die(), so -e would only cause surprising early exits here.
set -uo pipefail

# ---------------------------------------------------------------------------
# Presentation helpers (colors only when writing to a real terminal)
# ---------------------------------------------------------------------------
# [ -t 1 ]: only emit color/formatting escapes when stdout is a TTY, so piping
# or redirecting output yields clean plain text (and no stray escapes in files).
if [ -t 1 ]; then
  BOLD="$(tput bold 2>/dev/null || true)"
  RED="$(tput setaf 1 2>/dev/null || true)"
  GRN="$(tput setaf 2 2>/dev/null || true)"
  YEL="$(tput setaf 3 2>/dev/null || true)"
  DIM="$(tput dim 2>/dev/null || true)"
  RST="$(tput sgr0 2>/dev/null || true)"
else
  BOLD=""; RED=""; GRN=""; YEL=""; DIM=""; RST=""
fi

SELF="$(basename "$0")"

step() { printf '%s\n' "${BOLD}$*${RST}"; }
info() { printf '%s\n' "  ${DIM}$*${RST}"; }
ok()   { printf '%s\n' "  ${GRN}OK${RST}  $*"; }
warn() { printf '%s\n' "  ${YEL}!!${RST}  $*" >&2; }

die() {
  printf '\n%s %s\n' "${RED}${BOLD}Error:${RST}" "$*" >&2
  printf '%s\n' "Run ${BOLD}${SELF} --help${RST} for usage instructions." >&2
  exit 1
}

# Render a command as one copy/paste-able, safely-quoted line. Each external
# command is built as an array (a single source of truth), echoed through this,
# then executed as that same array — so what we print is exactly what we run, and
# you can paste it and tweak paths/flags by hand.
render_cmd() {
  local out="" arg
  for arg in "$@"; do
    out="$out $(printf '%q' "$arg")"
  done
  printf '%s\n' "${out# }"
}

# ---------------------------------------------------------------------------
# Reference data (links + model catalog)
# ---------------------------------------------------------------------------
LINK_BREW="https://brew.sh"
LINK_WHISPER="https://github.com/ggerganov/whisper.cpp"
MODELS_URL="https://huggingface.co/ggerganov/whisper.cpp/tree/main"
MODELS_BASEURL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main"

# Where models are stored (override with WHISPER_MODELS_DIR env var).
MODEL_DIR="${WHISPER_MODELS_DIR:-$HOME/whisper-models}"

# small/medium use the English-only (.en) models — more accurate for English.
# large has no English-only build, so it maps to the multilingual large-v3.
model_file() {
  case "$1" in
    small)  echo "ggml-small.en.bin"  ;;
    medium) echo "ggml-medium.en.bin" ;;
    large)  echo "ggml-large-v3.bin"  ;;
    *) return 1 ;;
  esac
}

model_size() {
  case "$1" in            # approximate download sizes, as of 2026-08-26
    small)  echo "~466 MB" ;;
    medium) echo "~1.5 GB" ;;
    large)  echo "~3.1 GB" ;;
    *) echo "unknown" ;;
  esac
}

# ---------------------------------------------------------------------------
# Usage / help  (also the default output when run with no arguments)
# ---------------------------------------------------------------------------
print_help() {
  cat <<EOF
${BOLD}${SELF}${RST} — transcribe an audio file to text with whisper.cpp

${BOLD}USAGE${RST}
  ${SELF} [--model small|medium|large] [--out FILE] [--] <audio-file>
  ${SELF} --install-model [--model small|medium|large]
  ${SELF} -h | --help
  ${SELF}                              # no arguments: prints this help

  Options may appear before the audio file in any order. Both --opt value and
  --opt=value forms are accepted (e.g. --model large or --model=large).

${BOLD}OPTIONS${RST}
  <audio-file>                 The audio to transcribe (required unless --install-model).
                               Any format macOS can decode: .m4a .mp3 .wav .aac .aiff .caf ...
  --model small|medium|large   Which whisper model to use (default: small)
  --out FILE                   Output text file (default: <audio-basename>.txt in CWD).
                               Its directory must already exist; an existing file is
                               never overwritten.
  --install-model              Download the chosen model and exit (no audio needed)
  --                           End of options: treat every following argument as the
                               audio file, not a flag. Use it for names that start
                               with a dash (e.g. -- -weird-name.m4a).
  -h, --help                   Show this help and exit

${BOLD}EXAMPLES${RST}
  ${SELF} meeting.m4a                         # small model -> meeting.txt
  ${SELF} --model large zoom-call.m4a         # best accuracy for messy Zoom audio
  ${SELF} --model medium --out notes.txt memo.m4a
  ${SELF} --install-model --model large       # just fetch the large model
  ${SELF} -- -dashfile.m4a                    # filename that begins with a dash

${BOLD}WHICH MODEL? (the "returns")${RST}
  Accuracy is roughly "100% minus word-error-rate" — how many words per 100 it
  gets right. Bigger models barely help on clean audio; they earn their keep on
  messy audio. Rough real-world numbers:

    Model    Size      Voice memo (1 speaker,      Zoom (cross-talk, compression,
                       phone held close)           mixed/bad mics)
    -----    ------    --------------------------  ------------------------------
    small    ~466 MB   ~96-97% accurate            ~84-88% accurate
    medium   ~1.5 GB   ~97%                        ~88-91%
    large    ~3.1 GB   ~98%                        ~90-94%

  Speed (on Apple Silicon w/ Metal): small ~5-8x realtime (a 10-min file in
  ~1-2 min), large ~0.7-1.5x realtime (a 10-min file in ~7-15 min). On a plain
  CPU with no acceleration, large can run slower than realtime.

  Rule of thumb:
    * Voice memos  -> ${BOLD}small${RST} is plenty; large is a waste of time.
    * Zoom / meetings -> ${BOLD}large${RST} actually matters (it roughly halves errors).
  Note: whisper.cpp does NOT label who spoke. If you need "Speaker 1 / Speaker 2",
  that is a separate tool (WhisperX).

${BOLD}REQUIREMENTS${RST}
  macOS        audio conversion uses the built-in afconvert (CoreAudio); no ffmpeg needed
  Homebrew     ${LINK_BREW}
  whisper-cpp  ${LINK_WHISPER}          (install: brew install whisper-cpp)
  models       ${MODELS_URL}

${BOLD}MODELS${RST}
  Stored in:   ${MODEL_DIR}
               (override with the WHISPER_MODELS_DIR environment variable)

    --model   file                  size
    -------   --------------------  --------
    small     ggml-small.en.bin     ~466 MB   English-only build
    medium    ggml-medium.en.bin    ~1.5 GB   English-only build
    large     ggml-large-v3.bin     ~3.1 GB   multilingual (no English-only build)

  Transcription always decodes as English (-l en), regardless of model.
  This script can download the chosen model for you from Hugging Face on demand
  (or ahead of time with --install-model); curl is required to do so.

${BOLD}UNDER THE HOOD (the commands this script runs)${RST}
  Each command is printed just before it runs, so you can copy/paste and tweak
  it by hand. There are three:

  1. Download the model (only if missing; needs curl):
       curl -L --fail --progress-bar -o <model>.part <hugging-face-url>

  2. Convert audio to whisper's required format (macOS afconvert / CoreAudio):
       afconvert -f WAVE -d LEI16@16000 -c 1 --mix <input> <tmp>.wav
         -f WAVE          WAV container
         -d LEI16@16000   little-endian 16-bit PCM at 16 kHz (whisper's input spec)
         -c 1 --mix       downmix to mono (average channels, not just drop one)

  3. Transcribe (whisper.cpp):
       whisper-cli -m <model> -f <tmp>.wav -l en -mc 0 -pp -otxt -of <out>
         -l en    force English decoding
         -mc 0    max-context 0: do NOT feed prior text back as context. This is
                  the fix for whisper's runaway repetition/hallucination loop on
                  silent or low-signal stretches of long recordings.
         -pp      print progress percentage while decoding
         -otxt    write a plain-text transcript
         -of      output base path (whisper appends ".txt")

  Speaker labels ("Speaker 1/2") are intentionally NOT enabled here — that needs
  a separate tool (WhisperX). This script just produces clean text.
EOF
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
MODEL="small"
OUT=""
AUDIO=""
INSTALL_MODEL="no"
SHOW_HELP="no"

if [ "$#" -eq 0 ]; then
  print_help
  exit 0
fi

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      SHOW_HELP="yes"; shift ;;
    --model)
      [ "$#" -ge 2 ] || die "--model needs a value (small, medium, or large)"
      MODEL="$2"; shift 2 ;;
    --model=*)
      MODEL="${1#*=}"; shift ;;
    --out)
      [ "$#" -ge 2 ] || die "--out needs a filename"
      OUT="$2"; shift 2 ;;
    --out=*)
      OUT="${1#*=}"; shift ;;
    --install-model)
      INSTALL_MODEL="yes"; shift ;;
    --)
      # End of options: everything after is positional. Route it through the
      # same single-audio-file guard as the normal positional branch below, so
      # "-- a b" or "a -- b" is rejected rather than silently picking one file.
      shift
      while [ "$#" -gt 0 ]; do
        [ -z "$AUDIO" ] || die "unexpected extra argument: $1 (only one audio file is allowed)"
        AUDIO="$1"; shift
      done
      break ;;
    -*)
      die "unknown option: $1" ;;
    *)
      [ -z "$AUDIO" ] || die "unexpected extra argument: $1 (only one audio file is allowed)"
      AUDIO="$1"; shift ;;
  esac
done

if [ "$SHOW_HELP" = "yes" ]; then
  print_help
  exit 0
fi

# Validate the model name early — it is needed by every path below.
if ! model_file "$MODEL" >/dev/null 2>&1; then
  die "invalid --model '$MODEL' (choose: small, medium, or large)"
fi

MODEL_FILE="$(model_file "$MODEL")"
MODEL_PATH="$MODEL_DIR/$MODEL_FILE"
MODEL_SIZE="$(model_size "$MODEL")"

# ---------------------------------------------------------------------------
# Model download helper
# ---------------------------------------------------------------------------
download_model() {
  command -v curl >/dev/null 2>&1 || die "curl is required to download models but was not found on your PATH (install curl, or download the model manually from $MODELS_URL)"
  local url="$MODELS_BASEURL/$MODEL_FILE"
  info "Downloading the '$MODEL' model ($MODEL_SIZE) from Hugging Face..."
  info "Source: $url"
  mkdir -p "$MODEL_DIR" || die "could not create the model directory '$MODEL_DIR' (check permissions and available disk space)"
  # Download to a .part sidecar first, then rename on success. An interrupted or
  # failed download leaves only the .part file, so a partial never masquerades as
  # a valid model at $MODEL_PATH. -L follows redirects; --fail turns HTTP errors
  # (e.g. 404) into a non-zero exit instead of a saved error page.
  local curl_cmd
  curl_cmd=(curl -L --fail --progress-bar -o "$MODEL_PATH.part" "$url")
  info "Command (copy/paste to run or tweak by hand):"
  printf '    %s\n\n' "$(render_cmd "${curl_cmd[@]}")"
  # Remove the partial file if we are interrupted (Ctrl-C) or killed mid-transfer;
  # without this, SIGINT during curl would abort before cleanup and defeat the
  # .part-atomicity design above, orphaning a partial download.
  trap 'rm -f "$MODEL_PATH.part"; exit 130' INT TERM
  if ! "${curl_cmd[@]}"; then
    rm -f "$MODEL_PATH.part"
    trap - INT TERM
    die "model download failed (check your connection, or download manually from $MODELS_URL)"
  fi
  trap - INT TERM
  # Rename is atomic within one filesystem — the model appears complete or not at all.
  mv "$MODEL_PATH.part" "$MODEL_PATH" || die "could not move the downloaded model into place at '$MODEL_PATH' (check permissions and available disk space)"
  ok "Model '$MODEL' installed at $MODEL_PATH."
}

# Ensure the model exists locally; offer to download it if missing.
# In --install-model mode the flag itself is the consent, so no prompt.
ensure_model() {
  step "Checking for the '$MODEL' model ($MODEL_FILE)..."
  if [ -f "$MODEL_PATH" ]; then
    ok "Model '$MODEL' found at $MODEL_PATH ($(du -h "$MODEL_PATH" 2>/dev/null | cut -f1))."
    return 0
  fi

  warn "Model '$MODEL' is not installed yet (expected at $MODEL_PATH)."

  local do_download="no"
  if [ "$INSTALL_MODEL" = "yes" ]; then
    do_download="yes"
  elif [ -t 0 ]; then
    # Only prompt interactively when stdin is a TTY; in a non-interactive run
    # (cron, pipe, CI) there is no one to answer, so fall through to the error.
    printf '%s' "    Download it now ($MODEL_SIZE)? [y/N] "
    read -r reply
    case "$reply" in
      y|Y|yes|YES) do_download="yes" ;;
    esac
  fi

  if [ "$do_download" != "yes" ]; then
    info "Install it later with:  $SELF --install-model --model $MODEL"
    info "Or download it manually from: $MODELS_URL"
    die "the '$MODEL' model is required but is not installed (see the two options just above to install it)"
  fi

  download_model
}

# ---------------------------------------------------------------------------
# Tool checks
# ---------------------------------------------------------------------------
# The whisper.cpp CLI has been renamed across releases: current builds ship
# "whisper-cli", the Homebrew formula historically exposed "whisper-cpp", and
# older/source builds used "whisper". Probe them in preference order.
find_whisper() {
  local b
  for b in whisper-cli whisper-cpp whisper; do
    if command -v "$b" >/dev/null 2>&1; then
      echo "$b"
      return 0
    fi
  done
  return 1
}

check_whisper() {
  step "Checking for whisper-cpp..."
  if WHISPER_BIN="$(find_whisper)"; then
    ok "whisper-cpp is installed at $(command -v "$WHISPER_BIN")."
    return 0
  fi
  warn "whisper-cpp was not found on your PATH."
  if command -v brew >/dev/null 2>&1; then
    info "Install it with:  brew install whisper-cpp"
  else
    info "Homebrew is not installed. Install Homebrew first: $LINK_BREW"
    info "Then install whisper-cpp with:  brew install whisper-cpp"
  fi
  info "Project page: $LINK_WHISPER"
  die "whisper-cpp is required but not installed"
}

# afconvert ships with macOS (CoreAudio). This script uses it instead of ffmpeg
# because CoreAudio decodes Apple formats (ALAC, Apple AAC) reliably, whereas
# ffmpeg's native ALAC decoder can emit "invalid samples per frame" glitches
# (silence/truncation) on Apple-encoded voice memos.
check_afconvert() {
  step "Checking for afconvert (macOS audio converter)..."
  if command -v afconvert >/dev/null 2>&1; then
    ok "afconvert is available at $(command -v afconvert)."
    return 0
  fi
  warn "afconvert was not found."
  info "This script is macOS-only; afconvert is part of macOS (CoreAudio)."
  die "afconvert is required but not found (this script must run on macOS)"
}

# ---------------------------------------------------------------------------
# --install-model path: fetch the model and exit (audio not required)
# ---------------------------------------------------------------------------
if [ "$INSTALL_MODEL" = "yes" ]; then
  step "Model installation requested (--install-model)."
  ensure_model
  printf '\n%s\n' "${GRN}${BOLD}Done.${RST} The '$MODEL' model is ready at: $MODEL_PATH"
  exit 0
fi

# ---------------------------------------------------------------------------
# Transcription path
# ---------------------------------------------------------------------------
check_whisper
check_afconvert

# Audio file must be supplied and must exist.
step "Checking the input audio file..."
[ -n "$AUDIO" ] || die "no audio file given (pass one as the last argument, e.g. $SELF meeting.m4a)"
[ -f "$AUDIO" ] || die "audio file '$AUDIO' does not exist (check the path and try again)"
ok "Audio file '$AUDIO' found."

# Decide the output filename and refuse to clobber an existing file.
step "Checking the output file..."
if [ -z "$OUT" ]; then
  base="$(basename "$AUDIO")"
  OUT="${base%.*}.txt"     # strip the audio extension, add .txt, in current dir
fi
{ [ -e "$OUT" ] || [ -L "$OUT" ]; } && die "output file '$OUT' already exists (refusing to overwrite; use --out to choose another name)"
out_dir="$(dirname "$OUT")"
[ -d "$out_dir" ] || die "output directory '$out_dir' does not exist (create it first, or choose a different --out path)"
ok "Transcript will be written to '$OUT'."

# Make sure the model is present (prompts to download if not).
ensure_model

# Create a temp working directory that auto-deletes when the script exits
# (success, error, or Ctrl-C) via the trap below.
step "Preparing a temporary workspace..."
TMPWORK="$(mktemp -d "${TMPDIR:-/tmp}/audio2text.XXXXXX")" || die "could not create a temporary working directory under ${TMPDIR:-/tmp} (check permissions and available disk space)"
trap 'rm -rf "$TMPWORK"' EXIT
ok "Temporary workspace ready at $TMPWORK (auto-deleted on exit)."

TMP_WAV="$TMPWORK/audio.wav"

# Convert the source audio to 16kHz mono 16-bit PCM WAV — exactly what
# whisper.cpp expects — using the macOS built-in afconvert (CoreAudio):
#   -f WAVE          WAV container
#   -d LEI16@16000   little-endian signed 16-bit PCM at 16000 Hz (whisper's spec)
#   -c 1             force mono output
#   --mix            downmix (average) stereo to mono, instead of dropping a channel
# CoreAudio decodes Apple formats (ALAC/AAC) reliably; ffmpeg's native ALAC
# decoder can glitch to silence/truncation on Apple-encoded files, which is why
# this script uses afconvert instead.
step "Converting the audio to a temporary 16kHz mono WAV (via afconvert)..."
info "Writing: $TMP_WAV"
afconvert_cmd=(afconvert -f WAVE -d LEI16@16000 -c 1 --mix "$AUDIO" "$TMP_WAV")
info "Command (copy/paste to run or tweak by hand):"
printf '    %s\n\n' "$(render_cmd "${afconvert_cmd[@]}")"
if ! "${afconvert_cmd[@]}"; then
  die "afconvert failed to convert '$AUDIO' (is it a valid, readable audio file?)"
fi
[ -s "$TMP_WAV" ] || die "conversion produced an empty WAV file; the source may be silent or corrupt"
ok "Conversion complete."

# Run whisper.cpp. -of sets an output *base* path and -otxt makes it append
# ".txt", i.e. it writes "$whisper_out_base.txt" — we cannot name the file
# directly. So we point it at a temp base, then move the result to $OUT below,
# giving the final file exactly the name the user asked for (or <basename>.txt).
# Baked-in flags:
#   -l en   force English decoding
#   -mc 0   max-context 0: do not carry prior transcribed text forward as context.
#           This is the fix for whisper's runaway repetition loop on silent /
#           low-signal stretches (it stops feeding its own output back into
#           itself). Safe on any whisper.cpp build.
#   -pp     print live progress percentage
step "Transcribing with whisper-cpp using the '$MODEL' model (this can take a while)..."
info "Model: $MODEL_PATH"
info "A long recording with the large model can run many minutes — this is normal, not a hang."
info "Progress prints below as a percentage; transcribed lines stream as they decode."
whisper_out_base="$TMPWORK/transcript"
whisper_cmd=("$WHISPER_BIN" -m "$MODEL_PATH" -f "$TMP_WAV" -l en -mc 0 -pp -otxt -of "$whisper_out_base")
info "Command (copy/paste to run or tweak by hand):"
printf '    %s\n\n' "$(render_cmd "${whisper_cmd[@]}")"
if ! "${whisper_cmd[@]}"; then
  die "whisper-cpp failed to transcribe the audio (the model file or converted WAV may be unreadable)"
fi
[ -f "$whisper_out_base.txt" ] || die "whisper-cpp finished but produced no transcript file"

step "Saving the transcript..."
# Re-check right before writing. The initial guard ran long ago — download +
# conversion + transcription can take an hour — so something may have appeared
# at $OUT since (most likely a second copy of this script run on the same file).
# Never clobber it: if $OUT now exists, save under the next free "<name>.N.txt"
# name instead, so the transcript we just spent real time producing is not lost.
final_out="$OUT"
if [ -e "$OUT" ] || [ -L "$OUT" ]; then
  n=1
  while [ -e "${OUT%.txt}.$n.txt" ] || [ -L "${OUT%.txt}.$n.txt" ]; do
    n=$((n + 1))
  done
  final_out="${OUT%.txt}.$n.txt"
  warn "'$OUT' appeared during transcription; not overwriting it."
fi
mv "$whisper_out_base.txt" "$final_out" || die "could not save the transcript to '$final_out' (check permissions and available disk space)"

printf '\n%s\n' "${GRN}${BOLD}Done.${RST} Transcript written to: ${BOLD}$final_out${RST}"
exit 0
