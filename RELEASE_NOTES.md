## Unreleased

**Fixes**
- Compressing to tar.gz, tar.xz or tar.bz2 with "delete source files" no longer loses the files when the second step is cancelled or fails. For every format the sources now go to the Trash, only after the archive is complete, and stay in place if the archiver reported warnings.
- Deleting `a*.txt` from an archive no longer also deletes `ab.txt`. For RAR, where the tool has no literal mode, such names are refused.
- Names with `й`, `ё`, `ü` and similar letters are passed to 7zz unchanged: deleting them works, and extracting one file no longer brings others with a name of the same length.
- Passwords with such letters are compatible with other programs. Archives made with older versions still open.
- Testing or extracting a damaged tar.gz reports the error instead of success.
- Adding to and deleting from archives without a password works again; 7zz used to stop at a password question.
- Updates are looked up in this repository.

## MacRAR 1.4.4

**Fixes**
- "Extract Here" on a tar.gz whose entries start with `./` no longer shows a false "already exists" warning; selecting items inside such archives extracts them (#3, reported by ahmetturk, fixed by IACBI).
- Creating or adding to a RAR archive no longer silently skips files whose names differ only in Unicode normalisation (typically Turkish and other accented names): `rar` is run without `-r`, so it adds exactly the chosen items instead of matching them by name (#9, reported by ilkerdrb, analysis by remrearas).
- File Associations: unticking a type (for example DMG) now hands it back to the app that had it before, instead of leaving MacRAR as its handler.
- Application bundles (.app, .framework, .pkg bundles…) inside an archive appear as a single item with the app icon, like in Finder, instead of an expandable folder. Extraction still copies the whole bundle.
- macOS metadata in archives (`__MACOSX` folders and `._` AppleDouble files) is hidden in the window and skipped on extraction, as Archive Utility does.
- Documentation: Finder Quick Actions (GitHub edition) and app services (App Store edition) are enabled in different System Settings panes; README and SUPPORT now describe both, including the macOS 13–14 location (#6, reported by IACBI).
- `release.sh publish` attaches only this version's section of RELEASE_NOTES.md to the GitHub release (#7, reported by IACBI).

Thanks to ahmetturk, IACBI, ilkerdrb and remrearas.

## MacRAR 1.4.3

Signed with Developer ID and notarized by Apple: open the DMG, drag MacRAR to Applications, done. Or `brew install --cask mstcvk/tap/macrar`.

**Finder and first launch**
- Fixed a broken type declaration in Info.plist: CAB, ARJ, LZH, ZST, CPIO, WIM, DEB, RPM, MSI, CHM, VHD and other 7-Zip formats now show the right-click commands and appear in the File Associations dialog.
- When launched from the DMG, Downloads or the Desktop, MacRAR offers to move itself to Applications and relaunch, since the Finder menu and file associations only work from there.
- The first-launch File Associations prompt and the update alert no longer pop up on top of an open password or progress dialog.
- Old-style multi-volume sets (`name.rar` + `name.r00`…, `name.zip` + `name.z01`…) selected together are processed once.

**Other fixes**
- "Download" in the update alert fetches the DMG directly.
- Dropping a mixed selection onto an open archive adds every dropped item (archive files were silently skipped).
- Opening an unreadable file no longer closes a window you already had open.
- New Help menu: user guide, release notes, report a problem.

**Requirements:** macOS 13+ (Apple Silicon and Intel). Creating RAR archives needs RARLAB's RAR for macOS (paid, 40-day trial); everything else is free.

Also on the Mac App Store as **Easy Mac Archiver**.
