# Run all tests
test:
    nvim --headless --clean -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua'}"

# Run a specific test file (e.g., just test-file parser)
test-file name:
    nvim --headless --clean -u tests/minimal_init.lua -c "PlenaryBustedFile tests/{{name}}_spec.lua"

# Run checkhealth
health:
    nvim --clean --cmd "set rtp+=." -c "checkhealth remapper"

# Open neovim with plugin loaded
dev:
    nvim --clean --cmd "set rtp+=." -c "lua require('remapper').setup({})"

# Generate help tags
helptags:
    nvim --clean --cmd "set rtp+=." -c "helptags doc/" -c "qa!"
