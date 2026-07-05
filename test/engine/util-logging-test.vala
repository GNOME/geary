/*
 * Copyright © 2026 Martin Alderson <martinalderson@gmail.com>
 *
 * This software is licensed under the GNU Lesser General Public License
 * (version 2.1 or later). See the COPYING file in this distribution.
 */

class Geary.Logging.SourceTest : TestCase {


    private class TestSource : GLib.Object, Logging.Source {

        public Logging.Source? logging_parent {
            owned get { return (Logging.Source?) this._logging_parent.get(); }
        }
        private GLib.WeakRef _logging_parent = GLib.WeakRef(null);

        public void set_logging_parent(Logging.Source parent) {
            this._logging_parent.set(parent);
        }

        public Logging.State to_logging_state() {
            return new Logging.State(this, "test");
        }

    }


    public SourceTest() {
        base("Geary.Logging.SourceTest");
        add_test("logging_parent_returns_parent",
                 logging_parent_returns_parent);
        add_test("logging_parent_null_after_parent_destroyed",
                 logging_parent_null_after_parent_destroyed);
        add_test("log_after_parent_destroyed",
                 log_after_parent_destroyed);
    }

    public void logging_parent_returns_parent() throws GLib.Error {
        var parent = new TestSource();
        var child = new TestSource();
        child.set_logging_parent(parent);
        GLib.assert(child.logging_parent == parent);
    }

    public void logging_parent_null_after_parent_destroyed()
        throws GLib.Error {
        var parent = new TestSource();
        var child = new TestSource();
        child.set_logging_parent(parent);
        parent = null;
        assert_null(child.logging_parent);
    }

    public void log_after_parent_destroyed() throws GLib.Error {
        var parent = new TestSource();
        var child = new TestSource();
        child.set_logging_parent(parent);
        parent = null;
        // Logging must walk the parent chain without touching the
        // destroyed parent. Prior to the fix for GNOME/geary#1666
        // this was a use-after-free.
        child.debug("test message %d", 42);
    }

}
