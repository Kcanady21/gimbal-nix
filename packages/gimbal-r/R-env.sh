## Gimbal OS (HANDOFF-16): the person's R profile and the build tools come
## first on PATH, its pkg-config files are found, its R packages are the
## site library, and the personal library exists, so install.packages()
## installs there without asking. No LD_LIBRARY_PATH: compiled packages
## record the profile's path themselves (etc/Makevars.site).
GIMBAL_R_PROFILE="${HOME}/.local/state/gimbal-r/profile"
for gimbal_dir in "@tools@" "${GIMBAL_R_PROFILE}/bin"; do
  case ":${PATH}:" in
    *":${gimbal_dir}:"*) ;;
    *) PATH="${gimbal_dir}${PATH:+:${PATH}}" ;;
  esac
done
for gimbal_dir in "${GIMBAL_R_PROFILE}/share/pkgconfig" "${GIMBAL_R_PROFILE}/lib/pkgconfig"; do
  case ":${PKG_CONFIG_PATH}:" in
    *":${gimbal_dir}:"*) ;;
    *) PKG_CONFIG_PATH="${gimbal_dir}${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}" ;;
  esac
done
# The profile is this R's "standard location" for libraries and headers,
# as /usr/lib and /usr/include are on Ubuntu: configure scripts that link
# `-lsqlite3` or include <proj.h> with no -L or -I find them. Both are read
# by the compiler only, never when a program runs.
for gimbal_var in LIBRARY_PATH:lib CPATH:include; do
  gimbal_dir="${GIMBAL_R_PROFILE}/${gimbal_var#*:}"
  gimbal_var=${gimbal_var%%:*}
  eval "gimbal_old=\${${gimbal_var}:-}"
  case ":${gimbal_old}:" in
    *":${gimbal_dir}:"*) ;;
    *) export "${gimbal_var}=${gimbal_dir}${gimbal_old:+:${gimbal_old}}" ;;
  esac
done
unset gimbal_dir gimbal_var gimbal_old
R_LIBS_SITE="${GIMBAL_R_PROFILE}/library"
: "${R_LIBS_USER:=${HOME}/R/x86_64-pc-linux-gnu-library/@rversion@}"
if [ -n "${HOME}" ] && [ -w "${HOME}" ] && [ ! -d "${R_LIBS_USER}" ]; then
  mkdir -p "${R_LIBS_USER}" 2>/dev/null || :
fi
GIMBAL_R=1
export PATH PKG_CONFIG_PATH R_LIBS_SITE R_LIBS_USER GIMBAL_R_PROFILE GIMBAL_R
