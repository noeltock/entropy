.PHONY: build test verify install install-check macos smoke skill-test
build test install install-check smoke:
	$(MAKE) -C apps/macos $@
macos: build
skill-test:
	bash skills/entropy/evals/test_show.sh
	bash skills/entropy/evals/run.sh --no-agent
verify: test smoke skill-test
