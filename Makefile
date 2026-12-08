.PHONY: all test check clean install update

all: test

.PHONY: install
install:
	go mod tidy

update:
	go mod tidy

.PHONY: check
check: test

test: update
	go test -cover github.com/moov-io/google-pay-decryptor/...

.PHONY: clean
clean:
ifeq ($(OS),Windows_NT)
	@echo "Skipping cleanup on Windows, currently unsupported."
else
	@rm -rf cover.out coverage.txt misspell* staticcheck*
	@rm -rf ./bin/
endif
