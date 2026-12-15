local function sync_theme_on_focus()
	local handle
	if vim.fn.has("mac") == 1 then
		handle = io.popen("defaults read -g AppleInterfaceStyle 2>/dev/null")
	elseif vim.fn.has("unix") == 1 then
		handle = io.popen("gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null")
	end

	if handle then
		local result = handle:read("*a")
		handle:close()

		local system_mode = result:match("[Dd]ark") and "dark" or "light"

		if vim.o.background ~= system_mode then
			vim.o.background = system_mode
			pcall(vim.cmd, "colorscheme " .. (vim.g.colors_name or "kanso"))
		end
	end
end

-- Create a single group for our workspace sync
local sync_group = vim.api.nvim_create_augroup("ZellijGhosttySync", { clear = true })

-- Handles both: Right after plugins load on startup, AND when switching windows mid-session
vim.api.nvim_create_autocmd({ "VimEnter", "FocusGained" }, {
	group = sync_group,
	callback = sync_theme_on_focus,
})

-- Disable auto-comment on new line
vim.api.nvim_create_autocmd({ "BufWinEnter" }, {
	callback = function()
		vim.cmd("set formatoptions-=cro")
	end,
})

-- Close certain filetypes with q
vim.api.nvim_create_autocmd({ "FileType" }, {
	pattern = {
		"netrw",
		"Jaq",
		"qf",
		"git",
		"help",
		"man",
		"lspinfo",
		"oil",
		"spectre_panel",
		"lir",
		"DressingSelect",
		"tsplayground",
		"",
	},
	callback = function()
		vim.cmd([[
      nnoremap <silent> <buffer> q :close<CR>
      set nobuflisted
    ]])
	end,
})

-- Close command-line window immediately
vim.api.nvim_create_autocmd({ "CmdWinEnter" }, {
	-- Scheduled: quitting inside the event leaves Neovim thinking cmdwin is still open
	callback = vim.schedule_wrap(function()
		if vim.fn.getcmdwintype() ~= "" then
			vim.cmd("quit")
		end
	end),
})

-- Equalize window sizes on resize
vim.api.nvim_create_autocmd({ "VimResized" }, {
	callback = function()
		vim.cmd("tabdo wincmd =")
	end,
})

-- Highlight yanked and pasted text
vim.api.nvim_create_autocmd({ "TextYankPost", "TextPutPost" }, {
	callback = function()
		vim.hl.hl_op({ higroup = "Visual", timeout = 40 })
	end,
})

-- Enable wrap and spell for certain filetypes
vim.api.nvim_create_autocmd({ "FileType" }, {
	pattern = { "gitcommit", "markdown", "NeogitCommitMessage" },
	callback = function()
		vim.opt_local.wrap = true
		vim.opt_local.spell = true
	end,
})

-- Kulala-specific keybindings for http filetypes
vim.api.nvim_create_autocmd("FileType", {
	pattern = "http",
	callback = function()
		local wk = require("which-key")
		local buf = vim.api.nvim_get_current_buf()
		wk.add({
			{
				"<cr>",
				function()
					require("kulala").run()
				end,
				noremap = true,
				buffer = buf,
			},
			{
				"[",
				function()
					require("kulala").jump_prev()
				end,
				noremap = true,
				buffer = buf,
			},
			{
				"]",
				function()
					require("kulala").jump_next()
				end,
				noremap = true,
				buffer = buf,
			},
			{
				"<leader>i",
				function()
					require("kulala").inspect()
				end,
				noremap = true,
				buffer = buf,
			},
			{
				"t",
				function()
					require("kulala").toggle_view()
				end,
				noremap = true,
				buffer = buf,
			},
		})
	end,
})

-- Set commentstring for kdl files
vim.api.nvim_create_autocmd("FileType", {
	pattern = "kdl",
	command = "silent! setlocal commentstring=//%s",
})

-- Unlink luasnip on cursor hold (if luasnip is installed)
vim.api.nvim_create_autocmd({ "CursorHold" }, {
	callback = function()
		local status_ok, luasnip = pcall(require, "luasnip")
		if not status_ok then
			return
		end
		if luasnip.expand_or_jumpable() then
			vim.cmd([[silent! lua require("luasnip").unlink_current()]])
		end
	end,
})

-- Set filetype for NeogitCommitMessage
vim.api.nvim_create_augroup("neogit-additions", {})
vim.api.nvim_create_autocmd("FileType", {
	group = "neogit-additions",
	pattern = "NeogitCommitMessage",
	command = "silent! set filetype=gitcommit",
})

local config_home = vim.fs.normalize("~/.config")
local project_root_markers = {
	-- Each folder directly under ~/.config is its own project
	function(_, path)
		return vim.fs.dirname(path) == config_home
	end,
	".git",
	".jj",
	"Cargo.toml",
	"pyproject.toml",
	"Makefile",
	"go.mod",
	"package.json",
}
vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
	group = vim.api.nvim_create_augroup("tiny-rooter", { clear = true }),
	callback = function(ev)
		-- Skip if it's not a real file
		if ev.match == "" or vim.bo[ev.buf].buftype ~= "" then
			return
		end
		-- Fall back to the file's own directory, which may not exist yet for a new file
		local dir = vim.fs.root(ev.buf, project_root_markers) or vim.fs.dirname(ev.match)
		if vim.fn.isdirectory(dir) == 1 then
			vim.cmd.bcd(vim.fn.fnameescape(dir))
		end
	end,
})

vim.api.nvim_create_autocmd("FileType", {
	group = vim.api.nvim_create_augroup("MarkdownConceal", { clear = true }),
	pattern = { "markdown", "tex", "typst" },
	callback = function()
		vim.opt_local.conceallevel = 2
		vim.opt_local.concealcursor = "nv"
	end,
})

-- Line num switching

local ln_toggle = vim.api.nvim_create_augroup("LineNumberToggle", { clear = true })
local ln_toggle_exclude = {
	"TelescopePrompt",
	"lazy",
	"mason",
	"checkhealth",
	"help",
	"Trouble",
	"fzf",
	"toggleterm",
	"startify",
	"undotree",
	"dashboard",
	"snacks_dashboard",
	"aerial",
}

local function has_value(tab, val)
	for _, value in ipairs(tab) do
		if value == val then
			return true
		end
	end
	return false
end

-- Enable relative numbers when entering a window or gaining focus
vim.api.nvim_create_autocmd({ "BufEnter", "FocusGained", "InsertLeave", "WinEnter" }, {
	group = ln_toggle,
	callback = function()
		if has_value(ln_toggle_exclude, vim.bo.filetype) then
			return
		end
		if vim.opt.number:get() and vim.api.nvim_get_mode().mode ~= "i" then
			vim.opt.relativenumber = true
		end
	end,
})

-- Disable relative numbers (fall back to absolute) when leaving a window or losing focus
vim.api.nvim_create_autocmd({ "BufLeave", "FocusLost", "InsertEnter", "WinLeave" }, {
	group = ln_toggle,
	callback = function()
		if has_value(ln_toggle_exclude, vim.bo.filetype) then
			return
		end
		if vim.opt.number:get() then
			vim.opt.relativenumber = false
		end
	end,
})
