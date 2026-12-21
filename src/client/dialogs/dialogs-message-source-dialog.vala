/*
 * Copyright 2026 Geary Contributors
 *
 * This software is licensed under the GNU Lesser General Public License
 * (version 2.1 or later). See the COPYING file in this distribution.
 */

/**
 * Displays the raw RFC 822 source of an email message in-app.
 */
[GtkTemplate (ui = "/org/gnome/Geary/message-source-dialog.ui")]
public class Dialogs.MessageSourceDialog : Adw.Dialog {


    [GtkChild] private unowned Gtk.TextView source_view;

    private string source;


    public MessageSourceDialog(string source) {
        this.source = source;
        this.source_view.buffer.text = source.make_valid();
    }

    [GtkCallback]
    private void on_copy_clicked() {
        get_clipboard().set_text(this.source);
    }

    [GtkCallback]
    private void on_save_as_clicked() {
        save_as.begin();
    }

    private async void save_as() {
        var dialog = new Gtk.FileDialog();
        dialog.title = _("Save Message Source");
        dialog.accept_label = _("Save");
        dialog.initial_name = "message.eml";

        try {
            GLib.File? dest = yield dialog.save(get_root() as Gtk.Window, null);
            if (dest != null) {
                string? new_etag = null;
                yield dest.replace_contents_async(
                    this.source.data,
                    null,
                    false,
                    GLib.FileCreateFlags.PRIVATE | GLib.FileCreateFlags.REPLACE_DESTINATION,
                    null,
                    out new_etag
                );
            }
        } catch (Gtk.DialogError.DISMISSED err) {
            // User cancelled
        } catch (GLib.Error err) {
            warning("Failed to save message source: %s", err.message);
        }
    }

}
