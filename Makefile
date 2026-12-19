


tags:
# I don't like --extras=+q b/c it duplicates most functions as M.foo when they're already foo on another line
#   but, it does get functions that are nested in another func, so maybe keep it on
#     i.e. iter.sort/iter.tolist (on my superiter type... htought
#   can always filter records that start with M\. and exclude those from prompt
		# ctags -R --extras=+q --languages=lua
		# for now try --extras w/o +q and only add if needed.. the private/hidden state is gonna be very rarely needed
		#    could always do a FIM toggle that switches to new run of ctags w/ diff arg
		# FYI not including markdown and various other config files that are not that important
		ctags -R
		# TODO! consider making a special tags file for consumers of this package to load with minimal (public only) symbols

.PHONY: tests
tests:
		fd "_test\.lua$$" | xargs -I_ nvim --headless -c 'PlenaryBustedFile _'

clean:
		rm -f tags


# TODO build a special tags file for ask-openai? or let it cache what it needs?
# ask.tags:
# 		ctags -R

# Full-mode e2e check: run the messages terminal buffer in a real tty via tmux.
# The tty is what makes nvim_open_term actually pump output (headless --headless
# may not), so this is the closest we get without opening a real GUI window.
.PHONY: e2e-messages
e2e-messages:
	@set -e; \
	result=$$(mktemp -t messages-e2e); \
	rm -f $$result; \
	tmux kill-session -t messages-e2e 2>/dev/null || true; \
	tmux new-session -d -s messages-e2e -x 120 -y 40 \
		"sh -c 'cd $(CURDIR) && E2E_RESULT_FILE=$$result E2E_KEEP_OPEN=$$E2E_KEEP_OPEN nvim --cmd \"set shortmess+=A\" -u NONE -i NONE --noplugin -c \"luafile e2e/messages_e2e.lua\"; sleep 3'"; \
	for i in $$(seq 1 80); do \
		if [ -s $$result ]; then break; fi; \
		sleep 0.25; \
	done; \
	if [ -z "$$E2E_KEEP_OPEN" ]; then \
		tmux kill-session -t messages-e2e 2>/dev/null || true; \
	fi; \
	if [ ! -s $$result ]; then echo "FAIL: nvim did not write the result file"; exit 1; fi; \
	cat $$result; echo; \
	if grep -q '"ok":true' $$result; then echo PASS; else echo FAIL; exit 1; fi; \
	if [ -n "$$E2E_KEEP_OPEN" ]; then \
		echo "e2e-messages: session left running (tmux attach -t messages-e2e)"; \
	fi

.PHONY: test-diff
test-diff:
	nvim --headless -c 'PlenaryBustedFile lua/devtools/diff/combined_test.lua' -c 'qa!'
