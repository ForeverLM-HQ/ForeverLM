# Sourced by the two scripts beside it: lays the maintainers' private repository
# over this checkout. FOREVERLM_RELEASE_TOKEN reads it; git asks for the token
# each time, so it is written nowhere.
git config --global credential.https://github.com.helper \
    '!f() { echo username=x-access-token; echo "password=$FOREVERLM_RELEASE_TOKEN"; }; f'
if [ ! -d ../foreverlm-private ]; then
    git clone --quiet https://github.com/ForeverLM-HQ/foreverlm-private.git ../foreverlm-private
fi
python3 ../foreverlm-private/overlay.py "$PWD" >/dev/null
