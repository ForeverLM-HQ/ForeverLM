# Sourced by the two scripts beside it: lays the maintainers' private repository
# over this checkout. FOREVERLM_RELEASE_TOKEN reads it; git asks for the token
# each time, so it is written nowhere.
#
# Xcode Cloud's own git configuration sends github.com through Apple's proxy,
# over http and only for the repositories it was given. These scripts use a
# configuration of their own, so the build's git keeps Apple's.
export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
GIT_CONFIG_GLOBAL="$(cd .. && pwd)/release.gitconfig"
export GIT_CONFIG_GLOBAL
git config --global url.https://github.com/.insteadOf http://github.com/
git config --global credential.https://github.com.helper \
    '!f() { echo username=x-access-token; echo "password=$FOREVERLM_RELEASE_TOKEN"; }; f'
if [ ! -d ../foreverlm-private ]; then
    git clone --quiet https://github.com/ForeverLM-HQ/foreverlm-private.git ../foreverlm-private
fi
python3 ../foreverlm-private/overlay.py "$PWD" >/dev/null
