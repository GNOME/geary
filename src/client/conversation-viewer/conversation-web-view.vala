/*
 * Copyright © 2016 Software Freedom Conservancy Inc.
 * Copyright © 2017-2020 Michael Gratton <mike@vee.net>
 *
 * This software is licensed under the GNU Lesser General Public License
 * (version 2.1 or later).  See the COPYING file in this distribution.
 */

public class ConversationWebView : Components.WebView {


    private const string DECEPTIVE_LINK_CLICKED = "deceptive_link_clicked";

    // Key codes we don't forward on to the super class on key press
    // since we want to override them elsewhere, especially
    // ConversationListBox.
    private const uint[] BLACKLISTED_KEY_CODES = {
        Gdk.Key.space,
        Gdk.Key.KP_Space,
        Gdk.Key.Up,
        Gdk.Key.Down,
        Gdk.Key.Page_Up,
        Gdk.Key.Page_Down,
        Gdk.Key.Home,
        Gdk.Key.End
    };

    /** Specifies the type of deceptive link text when clicked. */
    public enum DeceptiveText {
        // Keep this in sync with JS ConversationPageState
        /** No deceptive text found. */
        NOT_DECEPTIVE = 0,
        /** The link had an invalid HREF value. */
        DECEPTIVE_HREF = 1,
        /** The domain of the link's text did not match the HREF. */
        DECEPTIVE_DOMAIN = 2;
    }

    private static WebKit.UserStyleSheet? app_stylesheet = null;
    private static WebKit.UserScript? app_script = null;

    public static new void load_resources()
        throws Error {
        ConversationWebView.app_script = Components.WebView.load_app_script(
            "conversation-web-view.js"
        );
        ConversationWebView.app_stylesheet = Components.WebView.load_app_stylesheet(
            "conversation-web-view.css"
        );
    }


    /** Emitted when the user clicks on a link with deceptive text. */
    public signal void deceptive_link_clicked(
        DeceptiveText reason, string text, string href, Gdk.Rectangle location
    );


    /**
     * Constructs a new web view for displaying an email message body.
     *
     * A new WebKitGTK WebProcess will be constructed for this view.
     */
    public ConversationWebView(Application.Configuration config, GLib.File? cache_dir) {
        base(config, cache_dir);
        init();

        // These only need to be added when creating a new WebProcess,
        // not when sharing one
        this.user_content_manager.add_script(ConversationWebView.app_script);
        this.user_content_manager.add_style_sheet(ConversationWebView.app_stylesheet);
    }

    /**
     * Constructs a new web view for displaying an email message body.
     *
     * The WebKitGTK WebProcess will be shared with the related view's
     * process.
     */
    internal ConversationWebView.with_related_view(
        Application.Configuration config,
        GLib.File? cache_dir,
        ConversationWebView related
    ) {
        base.with_related_view(config, related);
        init();
    }

    /**
     * Returns the current selection, for prefill as find text.
     */
    public async string? get_selection_for_find() throws Error{
        return yield call_returning<string?>(
            Util.JS.callable("getSelectionForFind"), null
        );
    }

    /**
     * Returns the current selection, for quoting in a message.
     */
    public async string? get_selection_for_quoting() throws Error {
        return yield call_returning<string?>(
            Util.JS.callable("getSelectionForQuoting"), null
        );
    }

    /**
     * Returns the y value for a element, by its id
     */
    public async int? get_anchor_target_y(string anchor_body)
        throws GLib.Error {
        return yield call_returning<int?>(
            Util.JS.callable("getAnchorTargetY").string(anchor_body), null
        );
    }

    /**
     * Highlights user search terms in the message view.
     *
     * Returns the number of matching search terms.
     */
    public async uint highlight_search_terms(Gee.Collection<string> terms,
                                             GLib.Cancellable cancellable)
        throws GLib.IOError.CANCELLED {
        WebKit.FindController controller = get_find_controller();

        // Remove existing highlights
        controller.search_finish();

        // XXX WK2 doesn't deal with the multiple highlighting
        // required by search folder matches, only single highlighting
        // for a fine-like interface. For now, just highlight the
        // first term

        uint found = 0;
        bool finished = false;

        SourceFunc callback = this.highlight_search_terms.callback;
        ulong found_handler = controller.found_text.connect((count) => {
                if (!finished) {
                    found = count;
                    callback();
                }
            });
        ulong not_found_handler = controller.failed_to_find_text.connect(() => {
                if (!finished) {
                    callback();
                }
            });
        ulong cancelled_handler = cancellable.cancelled.connect(() => {
                if (!finished) {
                    // Do this at idle since per the docs for
                    // GLib.Cancellable.disconnect, disconnecting a
                    // handler from within a handler causes a deadlock.
                    GLib.Idle.add(() => callback());
                }
            });

        controller.search(
            Geary.Collection.first(terms),
            WebKit.FindOptions.CASE_INSENSITIVE |
            WebKit.FindOptions.WRAP_AROUND,
            128
        );

        yield;

        finished = true;
        controller.disconnect(found_handler);
        controller.disconnect(not_found_handler);
        cancellable.disconnect(cancelled_handler);

        if (cancellable.is_cancelled()) {
            throw new IOError.CANCELLED(
                "ConversationWebView highlight search terms cancelled"
            );
        }

        return found;
    }

    /**
     * Unmarks any search terms highlighted in the message view.
     */
    public void unmark_search_terms() {
        get_find_controller().search_finish();
    }

    private bool on_key_pressed(Gtk.EventControllerKey controller,
                                uint keyval,
                                uint keycode,
                                Gdk.ModifierType state) {
        // WebView consumes a number of key presses for scrolling
        // itself internally, but we want them to navigate around in
        // ConversationListBox instead.
        Gdk.ModifierType mods = state & (
            Gdk.ModifierType.CONTROL_MASK |
            Gdk.ModifierType.ALT_MASK |
            Gdk.ModifierType.SUPER_MASK
        );
        if (mods == 0 && (keyval in BLACKLISTED_KEY_CODES)) {
            var list_box = get_ancestor(typeof(ConversationListBox)) as ConversationListBox;
            if (list_box != null) {
                switch (keyval) {
                case Gdk.Key.space:
                case Gdk.Key.KP_Space:
                    if ((state & Gdk.ModifierType.SHIFT_MASK) != 0) {
                        list_box.focus_prev();
                    } else {
                        list_box.focus_next();
                    }
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Up:
                    list_box.scroll(Gtk.ScrollType.STEP_UP);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Down:
                    list_box.scroll(Gtk.ScrollType.STEP_DOWN);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Page_Up:
                    list_box.scroll(Gtk.ScrollType.PAGE_UP);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Page_Down:
                    list_box.scroll(Gtk.ScrollType.PAGE_DOWN);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Home:
                    list_box.scroll(Gtk.ScrollType.START);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.End:
                    list_box.scroll(Gtk.ScrollType.END);
                    return Gdk.EVENT_STOP;
                }
            }
        }
        return Gdk.EVENT_PROPAGATE;
    }

    public override void measure(Gtk.Orientation orientation,
                                 int for_size,
                                 out int minimum,
                                 out int natural,
                                 out int minimum_baseline,
                                 out int natural_baseline) {
        if (orientation == Gtk.Orientation.HORIZONTAL) {
            // We always want the view to be sized according to the available
            // space in the parent, not by the width of the web view.
            minimum = natural = 0;
        } else {
            // XXX clamp height to something not too outrageous so we
            // don't get an XServer error trying to allocate a massive
            // window.
            const uint max_pixels = 8 * 1024 * 1024;
            int width = get_width();
            int height = this.preferred_height;
            if (height * width > max_pixels) {
                height = (int) Math.floor(max_pixels / (double) width);
            }

            minimum = natural = height;
        }

        minimum_baseline = natural_baseline = -1;
    }

    private void init() {
        register_message_callback(
            DECEPTIVE_LINK_CLICKED, on_deceptive_link_clicked
        );

        this.notify["preferred-height"].connect(() => queue_resize());

        Gtk.EventControllerKey controller = new Gtk.EventControllerKey();
        controller.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        controller.key_pressed.connect(on_key_pressed);
        add_controller(controller);
    }

    private void on_deceptive_link_clicked(GLib.Variant? parameters) {
        var dict = new GLib.VariantDict(parameters);
        uint reason = (uint) dict.lookup_value(
            "reason", GLib.VariantType.DOUBLE
        ).get_double();

        string href = dict.lookup_value(
            "href", GLib.VariantType.STRING
        ).get_string();

        string text = dict.lookup_value(
            "text", GLib.VariantType.STRING
        ).get_string();

        Gdk.Rectangle location = Gdk.Rectangle();
        var location_dict = new GLib.VariantDict(
            dict.lookup_value("location", GLib.VariantType.VARDICT)
        );
        location.x = (int) location_dict.lookup_value(
            "x", GLib.VariantType.DOUBLE
        ).get_double();
        location.y = (int) location_dict.lookup_value(
            "y", GLib.VariantType.DOUBLE
        ).get_double();
        location.width = (int) location_dict.lookup_value(
            "width", GLib.VariantType.DOUBLE
        ).get_double();
        location.height = (int) location_dict.lookup_value(
            "height", GLib.VariantType.DOUBLE
        ).get_double();

        deceptive_link_clicked(
            (DeceptiveText) reason, text, href, location
        );
    }

}
