# Notes

The things you paste every day, in one Omarchy bar widget: text, links, email
addresses, passwords, logins and code snippets, kept in an encrypted vault on
your computer. Click one to copy it.

Plugin id: `techspawn.notes`

## What it does

- **Panel:** a searchable list, pinned notes first, then the most recently
  used. Filter tabs for the six kinds. Search looks at titles, usernames,
  websites, groups and the first 240 characters of notes that are not secret.
- Click a note or press `Enter` to copy it. `Shift+Enter` (or Shift+click)
  types it into the focused window instead.
- Passwords and logins are always secret, and any other note can be marked
  secret. Secret values are masked; **Show** reveals one for 15 seconds.
- A copied secret is marked sensitive (`wl-copy --sensitive`), so clipboard
  histories that honour that hint do not keep it, and it is cleared from the
  clipboard after 45 seconds unless you copied something else meanwhile.
  Usernames and notes that are not secret are copied normally and are not
  cleared.
- Logins and links can be opened in the browser (`http`, `https` and `mailto`
  addresses; an address without a scheme gets `https://`).
- A password generator (20 characters) in the editor.
- An unsaved draft survives closing the panel for 5 minutes, then it is
  dropped.
- **Backup** saves a passphrase-encrypted copy to `~/Documents`; **Import**
  reads such a backup, or a plain JSON file shaped like `{"items": [...]}`.
  Notes are matched by id: new ones are added, and an existing one is replaced
  only if the imported copy is newer. A plain JSON file you import is not
  encrypted or removed afterwards.

### Keyboard and mouse

| Key | Action |
| --- | --- |
| `Enter`, `Ctrl+C` | Copy (the password, for a login) |
| `Shift+Enter` | Type into the focused window |
| Up / Down, `Ctrl+K` / `Ctrl+J` | Select a note |
| `Ctrl+U` | Copy the username |
| `Ctrl+R` | Show or hide a secret |
| `Ctrl+O` | Open the website |
| `Ctrl+N`, `Ctrl+E` | New note, edit note |
| `Ctrl+P` | Pin or unpin |
| `Ctrl+Left` / `Ctrl+Right` | Switch filter |
| `Tab` | Next bar panel |
| `Esc` | Clear the search, then close |

In the editor, `Ctrl+S` saves and `Esc` goes back. Right-click a note to edit
it, middle-click to pin it.

For your own keybindings:

```bash
omarchy-shell techspawn.notes toggle
omarchy-shell techspawn.notes-add add password   # text, link, email, password, login or code
```

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-notes
omarchy bar put techspawn.notes
omarchy pkg add zenity   # only needed for Backup and Import
```

You can also use **Install plugin** in the Omarchy menu with the repository URL.

## Remove

```bash
omarchy plugin remove techspawn.notes
```

This leaves your notes in place, so installing again brings them back. To
delete them for good (make a backup first if you may want them):

```bash
rm -rf ~/.local/share/omarchy-notes
secret-tool clear service techspawn-notes account vault-key
```

Backups in `~/Documents` are yours to delete.

## Settings

| Key | Default | Meaning |
| --- | --- | --- |
| `clearSeconds` | `45` | Clear a copied secret from the clipboard after this many seconds. `0` never clears it. |
| `notify` | `true` | Notify when something is copied. |

```bash
omarchy bar set techspawn.notes clearSeconds 30 --json
omarchy bar set techspawn.notes notify false --json
```

Notifications never contain a note's title or contents.

## Dependencies

- `python` (standard library only) for `scripts/notes`
- `openssl` for the vault
- `libsecret` (`secret-tool`) and a running keyring such as `gnome-keyring`
- `wl-clipboard` (a version with `wl-copy --sensitive`) and `wtype`
- `gnupg` and `zenity` for Backup and Import
- `xdg-utils` to open websites, `omarchy-notification-send` for notifications

Zenity may not be on your system; the rest usually is on Omarchy.

## Files it reads and writes

| Path | What |
| --- | --- |
| `~/.local/share/omarchy-notes/vault.enc` | The encrypted vault (`$XDG_DATA_HOME` is respected) |
| `~/.local/share/omarchy-notes/vault.enc.bak` | The vault as it was before the last write |
| `~/.local/share/omarchy-notes/.lock`, `*.tmp` | Lock and temporary files used while writing |
| Login keyring, service `techspawn-notes` | The random vault key |
| `~/Documents/omarchy-notes-<date>.json.gpg` | Backups you ask for (a number is added rather than replacing one) |
| A file you choose | Read by Import |

The folder is kept at mode `0700` and the files, backups included, at `0600`.
That is re-applied when the shell starts the widget and on every helper run,
so files from an older version are tightened too. GnuPG uses its own
`~/.gnupg` during Backup and Import.

The plugin makes no network connections.

## How it protects your notes, and what it does not do

- The vault is encrypted with AES-256-CBC (`openssl enc`, PBKDF2) and
  authenticated with HMAC-SHA256. The 256-bit key is random and stored in your
  login keyring. Backups use GnuPG symmetric AES-256 with your passphrase.
- Note contents and the key are not passed as command-line arguments; they go
  to the helper programs over pipes (the key reaches `openssl` through its
  environment). One exception follows from how browsers work: when you open a
  note's website, its address is an argument of `xdg-open` and the browser.
- Secret values are loaded into the panel only when you show or edit a note.
  Titles, usernames, websites, groups and non-secret text are loaded when you
  open it.
- It is not a hardened password manager. Software running as your user can ask
  an unlocked keyring for the key, read the clipboard, or watch what is typed.
- If the keyring entry is lost, the vault cannot be opened. Keep a backup.

## License

MIT. See [LICENSE](LICENSE).
