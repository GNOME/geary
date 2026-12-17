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
public class Dialogs.MessageSourceDialog : Gtk.Dialog {


    [GtkChild] private unowned Gtk.TextView source_view;

    private string source;


    public MessageSourceDialog(Gtk.Window? parent, string source) {
        Object(
            transient_for: parent,
            use_header_bar: 1
        );

        this.source = source;
        this.source_view.buffer.text = source.make_valid();
    }

    public override bool key_press_event(Gdk.EventKey event) {
        if (event.keyval == Gdk.Key.Escape) {
            destroy();
            return Gdk.EVENT_STOP;
        }
        return base.key_press_event(event);
    }

    [GtkCallback]
    private void on_copy_clicked() {
        get_clipboard(Gdk.SELECTION_CLIPBOARD).set_text(this.source, -1);
    }

    [GtkCallback]
    private void on_save_as_clicked() {
        Gtk.FileChooserNative chooser = new Gtk.FileChooserNative(
            _("Save Message Source"),
            this,
            Gtk.FileChooserAction.SAVE,
            Stock._SAVE,
            Stock._CANCEL
        );
        chooser.set_current_name("message.eml");
        chooser.set_do_overwrite_confirmation(true);

        if (chooser.run() == Gtk.ResponseType.ACCEPT) {
            GLib.File? dest = chooser.get_file();
            if (dest != null) {
                save_async.begin(dest);
            }
        }
        chooser.destroy();
    }

    private async void save_async(GLib.File dest) {
        try {
            string? new_etag = null;
            yield dest.replace_contents_async(
                this.source.data,
                null,
                false,
                GLib.FileCreateFlags.PRIVATE | GLib.FileCreateFlags.REPLACE_DESTINATION,
                null,
                out new_etag
            );
        } catch (GLib.Error err) {
            warning("Failed to save message source: %s", err.message);
        }
    }

}
