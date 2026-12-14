# Notes

The things you paste every day, in one Omarchy bar widget: text, links, email
addresses, passwords, logins and code snippets, kept in an encrypted vault on
your computer. Click one to copy it.

Plugin id: `rajshimpi.notes`

## What it does

- **Panel:** a searchable list, pinned notes first, then the most recently
  used. Filter tabs for the six kinds. Search looks at titles, usernames,
  websites, groups and the first 240 characters of notes that are not secret.
  The vault takes up to 1000 notes (see [Limits](#limits)).
- Click a note or press `Enter` to copy it. `Shift+Enter` (or Shift+click)
  types a note that is not secret instead, into the window that was active
  when you pressed it. If another window is active half a second later, when
  the typing would start, or Hyprland cannot say which window is, nothing is
  typed and Notes reports an error.
- Secrets are never typed. For a password, the password of a login, or a note
  marked secret, `Shift+Enter` copies it the way `Enter` does and a
  notification says "Secrets are not typed. Copied instead: paste it where
  you want it." Typing goes through a virtual keyboard, which cannot be aimed
  at a window, so only pasting puts a secret where you decide.
- Passwords and logins are always secret, and any other note can be marked
  secret. Secret values are masked; **Show** reveals one for 15 seconds.
- A copied secret is marked sensitive (`wl-copy --sensitive`), so clipboard
  histories that honour that hint do not keep it, and it is cleared from the
  clipboard after 45 seconds, but only if the clipboard is read back then and
  still holds that secret. Something you copied meanwhile is left alone. If
  the clipboard cannot be read back at that moment, it is left alone as well,
  because it may hold something of yours by then, and a notification says
  that the copied secret was not cleared. Usernames and notes that are not
  secret are copied normally and are not cleared.
- "Copied" is only reported when `wl-copy` succeeded, and a note that could
  not be typed is reported as an error.
- Logins and links can be opened in the browser (`http`, `https` and `mailto`
  addresses; an address without a scheme gets `https://`).
- A password generator (20 characters) in the editor.
- Unsaved changes in the editor survive closing the panel for 5 minutes, then
  they are dropped; a password field you had made visible is masked again as
  soon as the panel closes. A note you opened in the editor and did not change
  is closed with the panel, so its secret does not stay loaded.
- **Backup** saves a passphrase-encrypted copy to `~/Documents`; **Import**
  reads such a backup, or a plain JSON file shaped like `{"items": [...]}`.
  Notes are matched by id: new ones are added, and an existing one is replaced
  only if the imported copy is newer. A plain JSON file you import is not
  encrypted or removed afterwards. A file larger than 32 MiB, or one with more
  than 1000 notes, is refused, and the passphrase and file dialogs close by
  themselves after 5 minutes.

### Keyboard and mouse

| Key | Action |
| --- | --- |
| `Enter`, `Ctrl+C` | Copy (the password, for a login) |
| `Shift+Enter` | Type a note that is not secret into the active window (nothing is typed if another window became active). A secret is copied instead, for you to paste |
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
omarchy-shell rajshimpi.notes toggle
omarchy-shell rajshimpi.notes-add add password   # text, link, email, password, login or code
```

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-notes --enable
```

That is all. The widget goes on the right side of the bar unless you pick
another section when asked; [Settings](#settings) shows how to move it later.

## Remove

```bash
omarchy plugin remove rajshimpi.notes
```

This takes the widget and its settings off the bar and leaves your notes in
place, so adding the plugin again brings them back. To delete everything the plugin
wrote (your notes are gone for good after this):

```bash
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-notes"
secret-tool clear service techspawn-notes account vault-key
rm -f ~/Documents/omarchy-notes-*.json.gpg*
```

The first line removes the vault, its previous version and the lock file, the
second the vault key from the keyring, the third the backups you made with
**Backup** (skip it to keep them; they open with your passphrase alone) and a
temporary file an interrupted Backup may have left beside them. The plugin
writes nothing else. If GnuPG had no `~/.gnupg` folder before your first
Backup or Import, it made one for itself; that folder is GnuPG's and other
programs may use it, so it is left alone.

## Settings

| Key | Default | Meaning |
| --- | --- | --- |
| `clearSeconds` | `45` | Clear a copied secret from the clipboard after this many seconds, at most `600`. `0` never clears it. |
| `notify` | `true` | Notify when something is copied. |

```bash
omarchy bar set rajshimpi.notes clearSeconds 30 --json
omarchy bar set rajshimpi.notes notify false --json
```

Notifications never contain a note's title or contents.

To move the widget to another section of the bar once it is there:

```bash
omarchy bar move rajshimpi.notes --section left   # left, centerBegin, center, centerEnd, tray or right
```

## Dependencies

- `python` 3 (standard library only) for `scripts/notes`
- `openssl` for the vault
- `libsecret` (`secret-tool`) and a running keyring such as `gnome-keyring`
- `wl-clipboard` (a version with `wl-copy --sensitive`) to copy
- `wtype`, only to type notes that are not secret, and `hyprctl` (part of
  Hyprland) to check which window is active before typing. Secrets are never
  given to `wtype`
- `gnupg` and `zenity`, only for Backup and Import
- `xdg-utils` to open websites, `omarchy-notification-send` for notifications
- `coreutils` (`timeout`, for the time limit on notifications)

`zenity` is the one most likely to be missing. Without it everything except
Backup and Import works, and those two say that it is missing.

## Files it reads and writes

| Path | What |
| --- | --- |
| `~/.local/share/omarchy-notes/vault.enc` | The encrypted vault (`$XDG_DATA_HOME` is respected) |
| `~/.local/share/omarchy-notes/vault.enc.bak` | The vault as it was before the last change |
| `~/.local/share/omarchy-notes/.lock` | Lock file; nothing is written into it |
| `~/.local/share/omarchy-notes/vault.enc*.tmp` | Temporary files that exist only while the vault is being written |
| Login keyring, service `techspawn-notes` | The random vault key |
| `~/Documents/omarchy-notes-<date>.json.gpg` | Backups you ask for (a number is added rather than replacing one), and `omarchy-notes-<date>.json.gpg.*.tmp` while one is being written |
| A file you choose | Read by Import |

The folder is kept at mode `0700` and the files, backups included, at `0600`.
That is re-applied when the shell starts the widget and on every helper run,
so files from an older version are tightened too.

The helper does not follow symbolic links to its files. The `omarchy-notes`
folder has to be a real folder that belongs to you: if a link or someone
else's folder is in its place, the helper reports that and neither reads nor
writes there. The same goes for a link in place of `vault.enc` or the lock
file, and permissions are never changed through a link. A backup only ever
takes a new name in `~/Documents` (which may itself be a link to wherever you
keep your documents): it does not replace a file there or go through a link
with that name. GnuPG uses its own `~/.gnupg` during Backup and Import.

No file is ever opened and overwritten. The vault, its `.bak` and a backup are
each written to a new temporary file beside them (created exclusively, with a
random name), synced, and renamed into place, so an interrupted write leaves
the previous file whole. A change to the vault is made under a lock, on the
vault as it is on disk at that moment.

The plugin makes no network connections.

## Limits

| What | Limit |
| --- | --- |
| Notes in the vault | 1000 |
| Title, group | 200 and 100 characters |
| Username, website | 320 and 4096 characters |
| The note itself (text, code, password, link, email) | 262144 characters |
| Backup passphrase | 1000 characters |
| `vault.enc`, or a file given to Import | 32 MiB |
| One answer from the helper to the panel | 4 MiB |
| What `hyprctl` says about the active window | 1 MiB |

A note over these limits is not saved, and the editor says which field is too
long. The helper reads at most 32 MiB of a file and refuses a larger one, and
the panel does not parse a longer answer. The panel keeps at most 1000 notes
in memory, each with its title, group, username and website cut to the lengths
above and its text as a 240-character preview (a link keeps its address); a
whole note is fetched only to show or edit it.

Version 1.1.0 had no limits. A vault it wrote still opens, up to 32 MiB. Notes
over a limit can still be copied, typed (if not secret) and backed up, and
shown or edited as long as one fits into a 4 MiB answer (to save it again it
has to be shortened).
If there are more than 1000 notes, or the list would not fit into one answer,
the panel lists the pinned first, then the most recently used, as many as fit,
and says how many of how many it shows.

### Time limits

The helper sets its own time limits. They do not depend on the panel, so they
hold just the same when `scripts/notes` is run from a key binding or a script.

- A run has 3 minutes. Export gets 5 minutes more for its dialog, Import 10
  for its two, and the background run that clears the clipboard later 10 as
  well, the longest wait that can be set.
- Every program the helper starts has a time limit, and never more than what
  is left of the run: the keyring 2 minutes (1 minute while the vault lock is
  held), `openssl` 30 seconds, `gpg` and `wtype` 1 minute, `wl-copy` 5 seconds,
  reading the clipboard back 3 seconds, asking Hyprland for the active window
  3 seconds, a notification 10 seconds, a dialog 5 minutes. When the time is
  up the program is killed, together with everything in its process group; it
  cannot refuse.
- 15 seconds after a run's time is over, the kernel ends the helper itself,
  whatever it is doing: 195 seconds after it started for an ordinary command,
  495 for Export, 795 for Import and for the run that clears the clipboard.
  The helper sets an alarm for this as the first thing it does and does not
  handle the signal. This is what ends a run that is stuck reading or writing
  on a disk that stopped answering. The vault is whole afterwards (it is only
  ever replaced by a finished file); at most a temporary file is left, which
  the next change removes.
- The vault lock is waited for 30 seconds at most. Then the command reports
  that Notes is busy; it never goes on without the lock. Only the helper
  itself holds the lock: the programs it starts cannot inherit it, so it is
  free again the moment the helper ends, however it ends. While the lock is
  held the helper runs only `openssl` and, for the very first note, the
  keyring commands that make the key.
- The panel does not wait for notifications and starts them through
  `timeout --kill-after=2 10`.

Two programs are meant to stay and are not waited for: `wl-copy` remains in
the background to hold what you copied, as it always does, and `xdg-open`
hands a website to your browser.

## How it protects your notes, and what it does not do

- The vault is encrypted with AES-256-CBC (`openssl enc`, PBKDF2-SHA256 with a
  new random salt on every write) and authenticated with HMAC-SHA256 over the
  ciphertext, which is checked before anything is decrypted. The 256-bit key is
  random and stored in your login keyring. Backups use GnuPG symmetric AES-256
  with your passphrase.
- Note contents, the vault key and the backup passphrase are not passed as
  command-line arguments or environment variables; they go to the helper
  programs over pipes. One exception follows from how browsers work: when you
  open a note's website, its address is an argument of `xdg-open` and the
  browser.
- Secret values are loaded into the panel only when you show or edit a note.
  Titles, usernames, websites, groups, link addresses and the first 240
  characters of other non-secret text are loaded when you open it.
- The clipboard is cleared only after it was read back and still held the
  copied secret. A few milliseconds pass between that check and the clearing;
  something copied in exactly that moment is cleared with it.
- Passwords, the passwords of logins and notes marked secret are never typed,
  only copied for you to paste. Typing goes through a virtual keyboard
  (`wtype`), and a virtual keyboard cannot be aimed at a window: the keys go
  to whatever has the keyboard at that instant, and nothing Notes can ask
  verifies where they land. The helper enforces this itself:
  `scripts/notes type` on a secret value copies it (sensitive, cleared later,
  as `copy` does), answers `"copied": true` and never starts `wtype`, whether
  the panel, a key binding or a script asked.
- What is not secret (a plain note, the username of a login) can be typed.
  Notes asks Hyprland for the active window (its address and process) when
  you press `Shift+Enter`, and again right before it starts `wtype`. If the
  answer is not the same window, or is missing, or does not come within 3
  seconds, nothing is typed. This does not cover everything: a few
  milliseconds pass between the last check and the first key; a long text
  takes a moment to type, and if the focus moves meanwhile the rest goes to
  the new window; and Hyprland keeps naming the window underneath as active
  while a launcher or a panel has the keyboard, so if you open one in that
  half second, the text goes there. Mark a note secret if it must not be
  typed anywhere by mistake.
- It is not a hardened password manager. Software running as your user can ask
  an unlocked keyring for the key, read the clipboard, or watch what is typed.
- If the keyring entry is lost, the vault cannot be opened. Keep a backup. The
  plugin never makes a new key while a vault exists, so a locked or missing
  keyring only gives an error. To start over without the old notes, move the
  `omarchy-notes` folder away; the next note you save makes a new key and
  vault, and **Import** brings a backup back in.
- If `vault.enc` is reported as damaged, the vault from before the last change
  is beside it: copy `vault.enc.bak` over `vault.enc`.

## License

MIT. See [LICENSE](LICENSE).
