#!/bin/bash 

# backup_dir <folder>
# Packs a folder into <folder>-<date>.tar.gz in the folder you're in now.
# If you're in the folder you're packing (or somewhere inside it), the file goes in its parent instead.
# Untarring it gives you that one folder back.
# NOTE: authored with claude opus 5.6 2026/12/26s
function backup_dir {
  
  # Is there anything to pack?
  if [ $# -eq 0 ]; then
    echo "usage: bak <folder> [more folders...]" >&2
    return 1
  fi

  # Check them all first, so nothing gets packed if one of them is wrong.
  local folder
  for folder in "$@"; do
    if [ ! -d "${folder}" ]; then
      echo "not a folder: ${folder}, nothing was backed up" >&2
      return 1
    fi
  done

  local current_dir="$(pwd -P)"
  for folder in "$@"; do
    # Full paths, so ".", "../x" and a trailing slash all work. The cd only happens inside $( ), so you stay where you are.
    local target_dir="$(CDPATH= cd -- "${folder}" && pwd -P)"
    if [ -z "${target_dir}" ]; then
      echo "can't open: ${folder}" >&2
      return 1
    fi
    local parent_dir="$(dirname "${target_dir}")"
    local target_name="$(basename "${target_dir}")"

    # Put it in the current folder, unless that's the target or inside it. Then tar would try to pack its own file.
    local output_dir="${current_dir}"
    if [[ "${current_dir}/" == "${target_dir}/"* ]]; then
      output_dir="${parent_dir}"
    fi

    # Two folders with the same name in the same second would get the same file name, so the next one gets a number.
    local backup_base="${output_dir}/${target_name}-$(date +"%Y%m%d-%H%M%S")"
    local backup_file="${backup_base}.tar.gz"
    local copy_number=2
    while [ -e "${backup_file}" ]; do
      backup_file="${backup_base}-${copy_number}.tar.gz"
      copy_number=$((copy_number + 1))
    done

    echo "Creating: ${backup_file}, pre-compress: $(du -sh "${target_dir}" | awk '{print $1}')"
    # -C goes to the parent first, so the tar holds "folder/..." and not the whole path. The exclude has to come before it.
    tar -czf "${backup_file}" \
      --exclude '.DS_Store' \
      -C "${parent_dir}" "${target_name}"
    if [ $? -ne 0 ]; then
      echo "something went wrong, don't trust ${backup_file}" >&2
      return 1
    fi

    echo "backed up to ${backup_file}, size: $(du -sh "${backup_file}" | awk '{print $1}')"
  done
}
export -f backup_dir