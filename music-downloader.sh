#!/usr/bin/env bash

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

MUSIC_DIR="$HOME/Music/Downloads"
CONFIG_DIR="$HOME/.config/music-downloader"
CONFIG_FILE="$CONFIG_DIR/config"

YT_IDS=()
AUDIO_ARGS=()

mkdir -p "$MUSIC_DIR" "$CONFIG_DIR"

# ── Dependency check ──────────────────────────────────────────────────────────

check_deps() {
    local missing=()
    for cmd in yt-dlp ffmpeg; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done
    if (( ${#missing[@]} > 0 )); then
        echo -e "${RED}Faltan dependencias: ${missing[*]}${NC}"
        echo ""
        echo "Instalar con:"
        echo "  sudo pacman -S yt-dlp ffmpeg   # Arch/Manjaro"
        echo "  sudo apt install yt-dlp ffmpeg # Debian/Ubuntu"
        exit 1
    fi
}

# ── Helpers ──────────────────────────────────────────────────────────────────

ffmpeg_has_encoder() {
    local name="$1"
    ffmpeg -hide_banner -encoders 2>/dev/null | awk -v n="$name" '
        $2 == n { found = 1 }
        END { exit !found }
    '
}

get_audio_args() {
    local fmt="$1"
    case "$fmt" in
        1 | flac)
            AUDIO_ARGS=(--audio-format flac --audio-quality 0)
            ;;
        2 | opus)
            if ffmpeg_has_encoder libopus; then
                AUDIO_ARGS=(--audio-format opus --audio-quality 0)
            else
                echo -e "${RED}Tu ffmpeg no incluye el codificador OPUS (libopus).${NC}"
                echo -e "${YELLOW}Instalalo con: sudo pacman -S ffmpeg  (Arch)  o  sudo apt install ffmpeg  (Debian/Ubuntu)${NC}"
                echo -e "${YELLOW}Descargando en M4A en su lugar...${NC}"
                AUDIO_ARGS=(--audio-format m4a --audio-quality 0)
            fi
            ;;
        3 | mp3)
            if ffmpeg_has_encoder libmp3lame; then
                AUDIO_ARGS=(--audio-format mp3 --audio-quality 0)
            else
                echo -e "${RED}Tu ffmpeg no incluye el codificador MP3 (libmp3lame).${NC}"
                echo -e "${YELLOW}Descargando en M4A en su lugar...${NC}"
                AUDIO_ARGS=(--audio-format m4a --audio-quality 0)
            fi
            ;;
        4 | m4a)
            AUDIO_ARGS=(--audio-format m4a --audio-quality 0)
            ;;
        *)
            AUDIO_ARGS=(--audio-format flac --audio-quality 0)
            ;;
    esac
}

# ── First-run config ─────────────────────────────────────────────────────────

setup_config() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        echo -e "${CYAN}Primera ejecución - Configurando...${NC}"
        echo ""
        echo -n "Carpeta de descarga [$MUSIC_DIR]: "
        read -r custom_dir
        if [[ -n "$custom_dir" ]]; then
            MUSIC_DIR="$custom_dir"
            mkdir -p "$MUSIC_DIR"
        fi
        echo "MUSIC_DIR=$MUSIC_DIR" > "$CONFIG_FILE"
        echo -e "${GREEN}Configuración guardada en $CONFIG_FILE${NC}"
    else
        source "$CONFIG_FILE"
        mkdir -p "$MUSIC_DIR"
    fi
}

# ── Menu principal ────────────────────────────────────────────────────────────

print_banner() {
    echo -e "${CYAN}"
    cat << 'EOF'
  ╦╔═╔═╗╔╦╗╔═╗  ╔═╗╔═╗╦═╗╦  ╦╔═╗╦═╗
  ╠╩╗║ ║ ║ ╠═╣  ╚═╗║╣ ╠╦╝╚╗╔╝║╣ ╠╦╝
  ╩ ╩╚═╝ ╩ ╩ ╩  ╚═╝╚═╝╩╚═ ╚╝ ╚═╝╩╚═
EOF
    echo -e "${NC}"
}

menu() {
    echo -e "${YELLOW}¿Qué querés descargar?${NC}"
    echo ""
    echo "  1) Canción de YouTube (URL)"
    echo "  2) Video de YouTube (URL)"
    echo "  3) Buscar y descargar de YouTube Music"
    echo "  4) Playlist de YouTube (audio)"
    echo "  5) Playlist de YouTube (video)"
    echo "  6) Buscar playlist en YouTube Music"
    echo "  7) Cambiar carpeta de descarga"
    echo "  8) Salir"
    echo ""
    echo -n "Opción [1-8]: "
}

# ── YouTube audio (URL directa) ──────────────────────────────────────────────

download_yt_audio() {
    echo -n "URL de YouTube: "
    read -r url
    [[ -z "$url" ]] && return

    echo ""
    echo "Formatos de audio:"
    echo "  1) FLAC (sin pérdida)"
    echo "  2) OPUS (excelente calidad, peso bajo)"
    echo "  3) MP3 320kbps"
    echo "  4) M4A/AAC 256kbps"
    echo -n "Formato [1-4, default=1]: "
    read -r fmt

    get_audio_args "${fmt:-1}"

    echo -e "\n${GREEN}Descargando audio...${NC}"
    yt-dlp \
        --no-playlist \
        -x "${AUDIO_ARGS[@]}" \
        --embed-metadata \
        --embed-thumbnail \
        --convert-thumbnails jpg \
        --paths "$MUSIC_DIR" \
        --output "%(title)s.%(ext)s" \
        --restrict-filenames \
        --no-overwrites \
        "$url"
    echo -e "${GREEN}¡Descargado! Guardado en: $MUSIC_DIR${NC}"
}

# ── YouTube video (URL directa) ──────────────────────────────────────────────

download_yt_video() {
    echo -n "URL de YouTube: "
    read -r url
    [[ -z "$url" ]] && return

    echo ""
    echo "Calidad de video:"
    echo "  1) Mejor disponible (hasta 4K)"
    echo "  2) 1080p"
    echo "  3) 720p"
    echo "  4) 480p"
    echo -n "Calidad [1-4, default=1]: "
    read -r qual

    local fmt_code
    case "${qual:-1}" in
        1) fmt_code="bestvideo+bestaudio/best" ;;
        2) fmt_code="bestvideo[height<=1080]+bestaudio/best[height<=1080]" ;;
        3) fmt_code="bestvideo[height<=720]+bestaudio/best[height<=720]" ;;
        4) fmt_code="bestvideo[height<=480]+bestaudio/best[height<=480]" ;;
        *) fmt_code="bestvideo+bestaudio/best" ;;
    esac

    echo -e "\n${GREEN}Descargando video...${NC}"
    yt-dlp \
        --no-playlist \
        -f "$fmt_code" \
        --merge-output-format mkv \
        --embed-metadata \
        --embed-thumbnail \
        --convert-thumbnails jpg \
        --paths "$MUSIC_DIR" \
        --output "%(title)s.%(ext)s" \
        --restrict-filenames \
        --no-overwrites \
        "$url"
    echo -e "${GREEN}¡Descargado! Guardado en: $MUSIC_DIR${NC}"
}

# ── YouTube Music search ─────────────────────────────────────────────────────

search_ytmusic() {
    local query="$1"
    local num_results="${2:-5}"
    local sep=$'\t'

    echo -e "${YELLOW}Buscando en YouTube Music: ${query}${NC}"
    echo ""

    local entries=()
    mapfile -t entries < <(yt-dlp "ytsearch${num_results}:${query}" \
        --flat-playlist \
        --print "%(id)s${sep}%(title)s${sep}%(channel)s${sep}%(duration_string)s" \
        2>/dev/null)

    if (( ${#entries[@]} == 0 )); then
        echo -e "${RED}No se encontraron resultados para: ${query}${NC}"
        YT_IDS=()
        return 1
    fi

    YT_IDS=()
    local i=1 entry id title channel dur
    for entry in "${entries[@]}"; do
        IFS=$'\t' read -r id title channel dur <<< "$entry"
        YT_IDS+=("$id")
        echo -e "  ${CYAN}${i}${NC}) ${title} — ${channel} [${dur}]"
        ((i++))
    done
    echo ""
}

download_ytmusic_search() {
    echo -n "Buscar canción (artista - nombre): "
    read -r query
    [[ -z "$query" ]] && return

    echo ""
    search_ytmusic "$query" 5 || return

    echo -n "Número de resultado a descargar [1-${#YT_IDS[@]}, default=1]: "
    read -r selection
    selection="${selection:-1}"

    if ! [[ "$selection" =~ ^[0-9]+$ ]] || (( selection < 1 || selection > ${#YT_IDS[@]} )); then
        echo -e "${RED}Selección inválida${NC}"
        return
    fi

    local url="https://www.youtube.com/watch?v=${YT_IDS[$((selection - 1))]}"

    echo ""
    echo "Formatos de audio:"
    echo "  1) FLAC (sin pérdida)"
    echo "  2) OPUS (excelente calidad, peso bajo)"
    echo "  3) MP3 320kbps"
    echo "  4) M4A/AAC 256kbps"
    echo -n "Formato [1-4, default=1]: "
    read -r fmt

    get_audio_args "${fmt:-1}"

    echo -e "\n${GREEN}Descargando resultado #${selection}...${NC}"
    yt-dlp \
        --no-playlist \
        "$url" \
        -x "${AUDIO_ARGS[@]}" \
        --embed-metadata \
        --embed-thumbnail \
        --convert-thumbnails jpg \
        --paths "$MUSIC_DIR" \
        --output "%(title)s.%(ext)s" \
        --restrict-filenames \
        --no-overwrites
    echo -e "${GREEN}¡Descargado! Guardado en: $MUSIC_DIR${NC}"
}

# ── Playlist YouTube ──────────────────────────────────────────────────────────

download_yt_playlist() {
    local mode="$1"
    echo -n "URL de la playlist de YouTube: "
    read -r url
    [[ -z "$url" ]] && return

    local extra_args=()
    if [[ "$mode" == "audio" ]]; then
        get_audio_args flac
        extra_args=(-x "${AUDIO_ARGS[@]}")
    else
        extra_args=(-f "bestvideo[height<=1080]+bestaudio/best" --merge-output-format mkv)
    fi

    echo -e "\n${GREEN}Descargando playlist ($mode)...${NC}"
    yt-dlp \
        --yes-playlist \
        "${extra_args[@]}" \
        --embed-metadata \
        --paths "$MUSIC_DIR" \
        --output "%(playlist_index)s - %(title)s.%(ext)s" \
        --restrict-filenames \
        --no-overwrites \
        --no-post-overrides \
        "$url"
    echo -e "${GREEN}¡Playlist descargada! Guardada en: $MUSIC_DIR${NC}"
}

# ── Playlist search ───────────────────────────────────────────────────────────

download_ytmusic_playlist_search() {
    echo -n "Buscar playlist en YouTube Music (nombre): "
    read -r query
    [[ -z "$query" ]] && return

    echo ""
    search_ytmusic "$query playlist" 10 || return

    echo -n "Número de playlist a descargar [1-${#YT_IDS[@]}, default=1]: "
    read -r selection
    selection="${selection:-1}"

    if ! [[ "$selection" =~ ^[0-9]+$ ]] || (( selection < 1 || selection > ${#YT_IDS[@]} )); then
        echo -e "${RED}Selección inválida${NC}"
        return
    fi

    local url="https://www.youtube.com/watch?v=${YT_IDS[$((selection - 1))]}"

    echo ""
    echo "  1) Descargar como audio (FLAC)"
    echo "  2) Descargar como video (1080p)"
    echo -n "Modo [1-2, default=1]: "
    read -r mode

    local extra_args=()
    if [[ "${mode:-1}" == "2" ]]; then
        extra_args=(-f "bestvideo[height<=1080]+bestaudio/best" --merge-output-format mkv)
    else
        get_audio_args flac
        extra_args=(-x "${AUDIO_ARGS[@]}")
    fi

    echo -e "\n${GREEN}Descargando playlist #${selection}...${NC}"
    yt-dlp \
        --no-playlist \
        "$url" \
        "${extra_args[@]}" \
        --embed-metadata \
        --paths "$MUSIC_DIR" \
        --output "%(title)s.%(ext)s" \
        --restrict-filenames \
        --no-overwrites
    echo -e "${GREEN}¡Playlist descargada! Guardada en: $MUSIC_DIR${NC}"
}

# ── Main ──────────────────────────────────────────────────────────────────────

main() {
    check_deps
    setup_config

    while true; do
        clear
        print_banner
        echo -e "Carpeta actual: ${CYAN}$MUSIC_DIR${NC}"
        echo ""
        menu
        read -r choice
        echo ""

        case "$choice" in
            1) download_yt_audio ;;
            2) download_yt_video ;;
            3) download_ytmusic_search ;;
            4) download_yt_playlist "audio" ;;
            5) download_yt_playlist "video" ;;
            6) download_ytmusic_playlist_search ;;
            7)
                echo -n "Nueva carpeta de descarga: "
                read -r new_dir
                if [[ -n "$new_dir" ]]; then
                    MUSIC_DIR="$new_dir"
                    mkdir -p "$MUSIC_DIR"
                    echo "MUSIC_DIR=$MUSIC_DIR" > "$CONFIG_FILE"
                    echo -e "${GREEN}Carpeta actualizada: $MUSIC_DIR${NC}"
                fi
                ;;
            8)
                echo -e "${GREEN}¡Chau!${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}Opción inválida${NC}"
                ;;
        esac

        echo ""
        echo -n "Presioná Enter para continuar..."
        read -r
    done
}

main "$@"
