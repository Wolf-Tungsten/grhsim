ARG BASE=grhsim-test:ubuntu22.04-clang22.1.8
FROM ${BASE}
RUN python3 -m pip install --no-cache-dir 'auditwheel==6.8.2' 'patchelf==0.17.2.4'
