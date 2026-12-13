/* Copyright 2016 Software Freedom Conservancy Inc.
 *
 * This software is licensed under the GNU Lesser General Public License
 * (version 2.1 or later).  See the COPYING file in this distribution.
 */

public class Sidebar.Tree : Adw.Bin {

    private class TreeNode : GLib.Object {
        public Sidebar.Branch branch;
        public Sidebar.Entry entry;
        public GLib.ListStore children = new GLib.ListStore(typeof(TreeNode));

        public signal void updated();

        public TreeNode(Sidebar.Branch branch, Sidebar.Entry entry) {
            this.branch = branch;
            this.entry = entry;
            this.entry.entry_changed.connect(on_entry_changed);
        }

        public void disconnect_entry() {
            this.entry.entry_changed.disconnect(on_entry_changed);
        }

        private void on_entry_changed() {
            updated();
        }
    }

    private class BranchInfo : GLib.Object {
        public Sidebar.Branch branch;
        public int position;
        public TreeNode root_node;
        public bool expanded_initially = false;

        public BranchInfo(Sidebar.Branch branch, int position, TreeNode root_node) {
            this.branch = branch;
            this.position = position;
            this.root_node = root_node;
        }
    }

    private class RowWidget : Gtk.Box {
        public Gtk.TreeExpander expander;
        public Gtk.Image icon;
        public Gtk.Label label;
        public Gtk.Label count_badge;

        public signal void clicked(Gtk.TreeListRow row, TreeNode node);

        private TreeNode? bound_node = null;
        private Gtk.TreeListRow? bound_row = null;
        private ulong updated_handler = 0;
        private ulong children_handler = 0;

        public RowWidget() {
            Object(orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);

            var content = new Gtk.Box(Gtk.Orientation.HORIZONTAL, 8);
            content.hexpand = true;

            var click = new Gtk.GestureClick();
            click.button = Gdk.BUTTON_PRIMARY;
            click.released.connect((n_press, x, y) => {
                if (this.bound_row != null && this.bound_node != null) {
                    clicked(this.bound_row, this.bound_node);
                }
            });
            content.add_controller(click);

            this.icon = new Gtk.Image();
            this.icon.pixel_size = 16;
            content.append(this.icon);

            this.label = new Gtk.Label(null);
            this.label.hexpand = true;
            this.label.xalign = 0;
            this.label.ellipsize = Pango.EllipsizeMode.END;
            content.append(this.label);

            this.count_badge = new Gtk.Label(null);
            this.count_badge.valign = Gtk.Align.CENTER;
            this.count_badge.add_css_class("count-badge");
            this.count_badge.add_css_class("numeric");
            content.append(this.count_badge);

            this.expander = new Gtk.TreeExpander();
            this.expander.hexpand = true;
            this.expander.indent_for_icon = false;
            this.expander.child = content;
            append(this.expander);
        }

        public void bind(Gtk.TreeListRow row, TreeNode node) {
            unbind();
            this.bound_row = row;
            this.bound_node = node;
            this.expander.list_row = row;
            update_from_node();
            this.updated_handler = node.updated.connect(update_from_node);
            this.children_handler = node.children.items_changed.connect(() => {
                update_expander_visibility();
            });
        }

        public void unbind() {
            if (this.bound_node != null) {
                if (this.updated_handler != 0) {
                    this.bound_node.disconnect(this.updated_handler);
                    this.updated_handler = 0;
                }
                if (this.children_handler != 0) {
                    this.bound_node.children.disconnect(this.children_handler);
                    this.children_handler = 0;
                }
                this.bound_node = null;
            }
            this.bound_row = null;
            this.expander.list_row = null;
        }

        private void update_from_node() {
            if (this.bound_node == null) {
                return;
            }

            Sidebar.Entry entry = this.bound_node.entry;
            bool is_header = (entry is Sidebar.Header);

            if (is_header) {
                add_css_class("sidebar-header");
            } else {
                remove_css_class("sidebar-header");
            }

            string? icon_name = is_header ? null : entry.get_sidebar_icon();
            if (icon_name != null && icon_name != "") {
                this.icon.icon_name = icon_name;
                this.icon.visible = true;
            } else {
                this.icon.icon_name = null;
                this.icon.visible = false;
            }

            this.label.label = entry.get_sidebar_name();

            bool emphasized = false;
            var emphasizable = entry as Sidebar.EmphasizableEntry;
            if (emphasizable != null) {
                emphasized = emphasizable.is_emphasized();
            }
            if (emphasized || is_header) {
                this.label.add_css_class("sidebar-emphasized");
            } else {
                this.label.remove_css_class("sidebar-emphasized");
            }

            string? tooltip = entry.get_sidebar_tooltip();
            this.tooltip_text = (tooltip != null && tooltip != "") ? tooltip : null;

            int count = entry.get_count();
            if (count > 0) {
                this.count_badge.label = count.to_string();
                this.count_badge.visible = true;
            } else {
                this.count_badge.visible = false;
            }

            update_expander_visibility();
        }

        private void update_expander_visibility() {
            if (this.bound_node != null) {
                this.expander.hide_expander = (this.bound_node.children.get_n_items() == 0);
            }
        }
    }

    private Gtk.ListView list_view;
    private GLib.ListStore root_model;
    private Gtk.TreeListModel tree_model;
    private Gtk.SingleSelection selection;

    private Gee.HashMap<Sidebar.Branch, BranchInfo> branches =
        new Gee.HashMap<Sidebar.Branch, BranchInfo>();
    private Gee.HashMap<Sidebar.Entry, TreeNode> entry_map =
        new Gee.HashMap<Sidebar.Entry, TreeNode>();

    private bool mask_entry_selected_signal = false;

    public signal void entry_selected(Sidebar.SelectableEntry selectable);

    public signal void entry_activated(Sidebar.SelectableEntry selectable);

    public signal void selected_entry_removed(Sidebar.SelectableEntry removed);

    public signal void branch_added(Sidebar.Branch branch);

    public signal void branch_removed(Sidebar.Branch branch);

    public signal void branch_shown(Sidebar.Branch branch, bool shown);

    public Tree(Gdk.ContentFormats formats, Gdk.DragAction actions, Gtk.IconTheme? theme = null) {
        this.root_model = new GLib.ListStore(typeof(TreeNode));
        this.tree_model = new Gtk.TreeListModel(
            this.root_model,
            false,
            false,
            create_child_model
        );
        this.selection = new Gtk.SingleSelection(this.tree_model);
        this.selection.autoselect = false;
        this.selection.can_unselect = true;
        this.selection.notify["selected"].connect(on_selection_changed);

        var factory = new Gtk.SignalListItemFactory();
        factory.setup.connect(on_factory_setup);
        factory.bind.connect(on_factory_bind);
        factory.unbind.connect(on_factory_unbind);

        this.list_view = new Gtk.ListView(this.selection, factory);
        this.list_view.add_css_class("navigation-sidebar");
        this.list_view.add_css_class("geary-sidebar");
        this.list_view.activate.connect(on_list_activate);

        this.child = this.list_view;
    }

    public override bool grab_focus() {
        return this.list_view.grab_focus();
    }

    public virtual bool accept_cursor_changed() {
        return true;
    }

    public bool has_branch(Sidebar.Branch branch) {
        return this.branches.has_key(branch);
    }

    public int get_position_for_branch(Sidebar.Branch branch) {
        BranchInfo? info = this.branches.get(branch);
        return (info != null) ? info.position : -1;
    }

    public void graft(Sidebar.Branch branch, int position) {
        assert(!has_branch(branch));

        TreeNode root_node = create_node_recursive(branch, branch.get_root());
        var info = new BranchInfo(branch, position, root_node);
        this.branches.set(branch, info);

        branch.entry_added.connect(on_branch_entry_added);
        branch.entry_removed.connect(on_branch_entry_removed);
        branch.entry_moved.connect(on_branch_entry_moved);
        branch.entry_reparented.connect(on_branch_entry_reparented);
        branch.children_reordered.connect(on_branch_children_reordered);
        branch.show_branch.connect(on_branch_shown);

        if (branch.get_show_branch()) {
            insert_branch_root(info);
            maybe_initial_expand(info);
        }

        branch_added(branch);
    }

    public void prune(Sidebar.Branch branch) {
        BranchInfo? info = this.branches.get(branch);
        if (info == null) {
            return;
        }

        branch.entry_added.disconnect(on_branch_entry_added);
        branch.entry_removed.disconnect(on_branch_entry_removed);
        branch.entry_moved.disconnect(on_branch_entry_moved);
        branch.entry_reparented.disconnect(on_branch_entry_reparented);
        branch.children_reordered.disconnect(on_branch_children_reordered);
        branch.show_branch.disconnect(on_branch_shown);

        remove_branch_root(info);
        destroy_node_recursive(info.root_node);
        this.branches.unset(branch);

        branch_removed(branch);
    }

    public bool is_selected(Sidebar.Entry entry) {
        TreeNode? node = this.entry_map.get(entry);
        if (node == null) {
            return false;
        }
        Gtk.TreeListRow? selected_row = this.selection.selected_item as Gtk.TreeListRow;
        return (selected_row != null && selected_row.item == node);
    }

    public bool place_cursor(Sidebar.Entry entry, bool mask_signal) {
        TreeNode? node = this.entry_map.get(entry);
        if (node == null) {
            return false;
        }

        expand_ancestors(node.branch, entry);

        uint pos;
        if (!find_position_for_node(node, out pos)) {
            return false;
        }

        this.mask_entry_selected_signal = mask_signal;
        this.selection.selected = pos;
        this.mask_entry_selected_signal = false;
        return true;
    }

    public void unselect_all() {
        this.mask_entry_selected_signal = true;
        this.selection.selected = Gtk.INVALID_LIST_POSITION;
        this.mask_entry_selected_signal = false;
    }

    private GLib.ListModel? create_child_model(GLib.Object item) {
        TreeNode? node = item as TreeNode;
        if (node == null) {
            return null;
        }
        return node.children;
    }

    private void on_factory_setup(GLib.Object obj) {
        Gtk.ListItem list_item = (Gtk.ListItem) obj;
        var widget = new RowWidget();
        widget.clicked.connect(on_row_clicked);
        list_item.child = widget;
    }

    private void on_row_clicked(Gtk.TreeListRow row, TreeNode node) {
        var selectable = node.entry as Sidebar.SelectableEntry;
        if (selectable != null) {
            entry_activated(selectable);
        } else if (node.children.get_n_items() > 0) {
            row.expanded = !row.expanded;
        }
    }

    private void on_factory_bind(GLib.Object obj) {
        Gtk.ListItem list_item = (Gtk.ListItem) obj;
        Gtk.TreeListRow? row = list_item.item as Gtk.TreeListRow;
        RowWidget? widget = list_item.child as RowWidget;
        if (row == null || widget == null) {
            return;
        }

        TreeNode? node = row.item as TreeNode;
        if (node == null) {
            return;
        }

        list_item.selectable = (node.entry is Sidebar.SelectableEntry);
        list_item.activatable = true;
        widget.bind(row, node);
    }

    private void on_factory_unbind(GLib.Object obj) {
        Gtk.ListItem list_item = (Gtk.ListItem) obj;
        RowWidget? widget = list_item.child as RowWidget;
        if (widget != null) {
            widget.unbind();
        }
    }

    private void on_selection_changed() {
        if (this.mask_entry_selected_signal) {
            return;
        }

        Gtk.TreeListRow? row = this.selection.selected_item as Gtk.TreeListRow;
        TreeNode? node = (row != null) ? (row.item as TreeNode) : null;
        if (node == null) {
            return;
        }

        var selectable = node.entry as Sidebar.SelectableEntry;
        if (selectable != null) {
            if (accept_cursor_changed()) {
                entry_selected(selectable);
                var expandable = node.entry as Sidebar.ExpandableEntry;
                if (expandable != null && expandable.expand_on_select()) {
                    row.expanded = true;
                }
            }
        }
    }

    private void on_list_activate(uint position) {
        Gtk.TreeListRow? row = this.tree_model.get_item(position) as Gtk.TreeListRow;
        TreeNode? node = (row != null) ? (row.item as TreeNode) : null;
        if (node == null) {
            return;
        }

        var selectable = node.entry as Sidebar.SelectableEntry;
        if (selectable != null) {
            entry_activated(selectable);
        } else if (node.children.get_n_items() > 0) {
            row.expanded = !row.expanded;
        }
    }

    private TreeNode create_node_recursive(Sidebar.Branch branch, Sidebar.Entry entry) {
        var node = new TreeNode(branch, entry);
        this.entry_map.set(entry, node);
        entry.grafted(this);

        Gee.List<Sidebar.Entry>? children = branch.get_children(entry);
        if (children != null) {
            foreach (Sidebar.Entry child in children) {
                node.children.append(create_node_recursive(branch, child));
            }
        }
        return node;
    }

    private void destroy_node_recursive(TreeNode node) {
        uint n = node.children.get_n_items();
        for (uint i = 0; i < n; i++) {
            TreeNode? child = node.children.get_item(i) as TreeNode;
            if (child != null) {
                destroy_node_recursive(child);
            }
        }
        node.children.remove_all();
        node.disconnect_entry();
        this.entry_map.unset(node.entry);
        node.entry.pruned(this);
    }

    private void insert_branch_root(BranchInfo info) {
        uint n = this.root_model.get_n_items();
        uint insert_pos = n;
        for (uint i = 0; i < n; i++) {
            TreeNode? existing = this.root_model.get_item(i) as TreeNode;
            if (existing != null) {
                BranchInfo? existing_info = this.branches.get(existing.branch);
                if (existing_info != null && existing_info.position > info.position) {
                    insert_pos = i;
                    break;
                }
            }
        }
        this.root_model.insert(insert_pos, info.root_node);
    }

    private void remove_branch_root(BranchInfo info) {
        uint pos;
        if (this.root_model.find(info.root_node, out pos)) {
            this.root_model.remove(pos);
        }
    }

    private void maybe_initial_expand(BranchInfo info) {
        if (info.expanded_initially) {
            return;
        }
        if (info.branch.is_startup_open_grouping() ||
            info.branch.is_startup_expand_to_first_child() ||
            info.branch.is_auto_open_on_new_child()) {
            if (info.root_node.children.get_n_items() > 0) {
                Gtk.TreeListRow? row = find_row_for_node(info.root_node);
                if (row != null) {
                    row.expanded = true;
                    info.expanded_initially = true;
                }
            }
        }
    }

    private void expand_ancestors(Sidebar.Branch branch, Sidebar.Entry entry) {
        var ancestors = new Gee.ArrayList<Sidebar.Entry>();
        Sidebar.Entry? cur = branch.get_parent(entry);
        while (cur != null) {
            ancestors.insert(0, cur);
            cur = branch.get_parent(cur);
        }
        foreach (Sidebar.Entry ancestor in ancestors) {
            TreeNode? ancestor_node = this.entry_map.get(ancestor);
            if (ancestor_node != null) {
                Gtk.TreeListRow? row = find_row_for_node(ancestor_node);
                if (row != null) {
                    row.expanded = true;
                }
            }
        }
    }

    private Gtk.TreeListRow? find_row_for_node(TreeNode target) {
        uint pos;
        if (find_position_for_node(target, out pos)) {
            return this.tree_model.get_item(pos) as Gtk.TreeListRow;
        }
        return null;
    }

    private bool find_position_for_node(TreeNode target, out uint position) {
        uint n = this.tree_model.get_n_items();
        for (uint i = 0; i < n; i++) {
            Gtk.TreeListRow? row = this.tree_model.get_item(i) as Gtk.TreeListRow;
            if (row != null && row.item == target) {
                position = i;
                return true;
            }
        }
        position = Gtk.INVALID_LIST_POSITION;
        return false;
    }

    private uint get_sorted_index(Sidebar.Branch branch, Sidebar.Entry parent, Sidebar.Entry child) {
        Gee.List<Sidebar.Entry>? children = branch.get_children(parent);
        if (children != null) {
            int idx = children.index_of(child);
            if (idx >= 0) {
                return (uint) idx;
            }
        }
        TreeNode? parent_node = this.entry_map.get(parent);
        return (parent_node != null) ? parent_node.children.get_n_items() : 0;
    }

    private void on_branch_entry_added(Sidebar.Branch branch, Sidebar.Entry entry) {
        Sidebar.Entry? parent = branch.get_parent(entry);
        if (parent == null) {
            return;
        }

        TreeNode? parent_node = this.entry_map.get(parent);
        if (parent_node == null) {
            return;
        }

        TreeNode node = create_node_recursive(branch, entry);
        uint idx = get_sorted_index(branch, parent, entry);
        if (idx > parent_node.children.get_n_items()) {
            idx = parent_node.children.get_n_items();
        }
        parent_node.children.insert(idx, node);

        BranchInfo? info = this.branches.get(branch);
        if (info != null && parent == branch.get_root()) {
            maybe_initial_expand(info);
        } else if (branch.is_auto_open_on_new_child()) {
            Gtk.TreeListRow? parent_row = find_row_for_node(parent_node);
            if (parent_row != null) {
                parent_row.expanded = true;
            }
        }
    }

    private void on_branch_entry_removed(Sidebar.Branch branch, Sidebar.Entry entry) {
        TreeNode? node = this.entry_map.get(entry);
        if (node == null) {
            return;
        }

        bool was_selected = is_selected(entry);
        remove_node_from_parent_store(branch, node);
        destroy_node_recursive(node);

        if (was_selected) {
            var selectable = entry as Sidebar.SelectableEntry;
            if (selectable != null) {
                selected_entry_removed(selectable);
            }
        }
    }

    private void remove_node_from_parent_store(Sidebar.Branch branch, TreeNode node) {
        BranchInfo? info = this.branches.get(branch);
        if (info == null) {
            return;
        }
        remove_node_recursive_search(info.root_node, node);
    }

    private bool remove_node_recursive_search(TreeNode current, TreeNode target) {
        uint pos;
        if (current.children.find(target, out pos)) {
            current.children.remove(pos);
            return true;
        }
        uint n = current.children.get_n_items();
        for (uint i = 0; i < n; i++) {
            TreeNode? child = current.children.get_item(i) as TreeNode;
            if (child != null && remove_node_recursive_search(child, target)) {
                return true;
            }
        }
        return false;
    }

    private void on_branch_entry_moved(Sidebar.Branch branch, Sidebar.Entry entry) {
        Sidebar.Entry? parent = branch.get_parent(entry);
        if (parent != null) {
            on_branch_children_reordered(branch, parent);
        }
    }

    private void on_branch_entry_reparented(Sidebar.Branch branch,
                                            Sidebar.Entry entry,
                                            Sidebar.Entry old_parent) {
        TreeNode? node = this.entry_map.get(entry);
        TreeNode? old_parent_node = this.entry_map.get(old_parent);
        Sidebar.Entry? new_parent = branch.get_parent(entry);
        TreeNode? new_parent_node = (new_parent != null) ? this.entry_map.get(new_parent) : null;

        if (node == null || old_parent_node == null || new_parent_node == null) {
            return;
        }

        uint old_pos;
        if (old_parent_node.children.find(node, out old_pos)) {
            old_parent_node.children.remove(old_pos);
        }

        uint new_idx = get_sorted_index(branch, new_parent, entry);
        if (new_idx > new_parent_node.children.get_n_items()) {
            new_idx = new_parent_node.children.get_n_items();
        }
        new_parent_node.children.insert(new_idx, node);
    }

    private void on_branch_children_reordered(Sidebar.Branch branch, Sidebar.Entry parent) {
        TreeNode? parent_node = this.entry_map.get(parent);
        if (parent_node == null) {
            return;
        }

        Gee.List<Sidebar.Entry>? sorted = branch.get_children(parent);
        if (sorted == null) {
            return;
        }

        bool was_selected = false;
        Sidebar.Entry? selected_entry = null;
        Gtk.TreeListRow? selected_row = this.selection.selected_item as Gtk.TreeListRow;
        if (selected_row != null) {
            TreeNode? sel_node = selected_row.item as TreeNode;
            if (sel_node != null && sorted.contains(sel_node.entry)) {
                was_selected = true;
                selected_entry = sel_node.entry;
            }
        }

        var reordered = new GLib.Object[0];
        foreach (Sidebar.Entry child_entry in sorted) {
            TreeNode? child_node = this.entry_map.get(child_entry);
            if (child_node != null) {
                reordered += child_node;
            }
        }

        this.mask_entry_selected_signal = true;
        parent_node.children.splice(0, parent_node.children.get_n_items(), reordered);
        this.mask_entry_selected_signal = false;

        if (was_selected && selected_entry != null) {
            place_cursor(selected_entry, true);
        }
    }

    private void on_branch_shown(Sidebar.Branch branch, bool shown) {
        BranchInfo? info = this.branches.get(branch);
        if (info == null) {
            return;
        }

        if (shown) {
            uint pos;
            if (!this.root_model.find(info.root_node, out pos)) {
                insert_branch_root(info);
                maybe_initial_expand(info);
            }
        } else {
            remove_branch_root(info);
        }

        branch_shown(branch, shown);
    }
}
