-- LazyVim already sets up nvim-treesitter (main branch): parser installation,
-- highlighting, indent and folds. Only extend its parser list here; overriding
-- `config` would replace LazyVim's setup.
return {
  "nvim-treesitter/nvim-treesitter",
  opts = {
    ensure_installed = { "cpp", "lua", "python", "cuda" },
  },
}
