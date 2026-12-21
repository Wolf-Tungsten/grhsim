ARG BASE=grhsim-test:ubuntu22.04-clang22.1.8
FROM ${BASE}
RUN test "$(clang -dumpversion)" = 22.1.8 \
    && test "$(clang++ -dumpversion)" = 22.1.8 \
    && apt-get update && apt-get install -y --no-install-recommends \
        git ninja-build pkg-config python3-dev \
    && test -d /usr/include/c++/11 && test ! -d /usr/include/c++/12 \
    && rm -rf /var/lib/apt/lists/*
RUN python3 -m pip install --no-cache-dir 'cmake>=3.26,<4' 'scikit-build-core>=0.10,<0.12'
