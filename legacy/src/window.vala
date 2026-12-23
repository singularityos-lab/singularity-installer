using Sit;
using Singularity;
using Singularity.Widgets;

namespace Singularity.Apps {

    public class InstallerWindow : Singularity.Widgets.Window {

        private string mode;
        private string[] seq;
        private int wizard_count;
        private int current = 0;

        private Sit.Stack stack;
        private StepIsland island;

        private string[] languages = {
            "English (United States)", "Italiano", "Espanol",
            "Francais", "Deutsch", "Portugues (Brasil)"
        };

        private string[] disk_name = {};
        private string[] disk_size = {};
        private string[] disk_dev = {};
        private string[] disk_icons = {};

        private string sel_language;
        private string sel_keyboard = "";
        private string sel_keyboard_id = "";
        private Singularity.Widgets.SectionedList? kbd_list = null;
        private string[] timezones = {};
        private string sel_timezone = "UTC";
        private bool tz_picked = false;
        private SelectionRow? tz_row = null;
        private bool kbd_picked = false;
        private bool kbd_auto = false;
        private Gee.HashMap<string, string> kbd_labels;
        private int sel_disk = -1;
        private string[] all_disk_name = {};
        private string[] all_disk_size = {};
        private string[] all_disk_dev = {};
        private string[] all_disk_icons = {};
        private bool make_key = false;
        private Sit.Button[] disk_btns = {};
        private Sit.Image[] disk_checks = {};
        private Label disk_warning;

        private EntryRow name_row;
        private EntryRow user_row;
        private PasswordRow pass_row;
        private PasswordRow confirm_row;
        private EntryRow host_row;
        private SwitchRow login_row;
        private PreferencesGroup account_group;
        private PreferencesGroup summary_group;
        private bool user_edited = false;
        private bool syncing_user = false;
        private string sel_avatar = "";
        private string sel_avatar_custom = "";
        private string sel_theme = "dual";
        private Button[] theme_btns = {};
        private Image[] theme_checks = {};
        private Avatar add_avatar;
        private Gee.ArrayList<Avatar> avatar_widgets;

        private Singularity.Widgets.CircularProgress ring;
        private Label install_status;
        private Label install_hint;
        private double progress = 0.0;
        private int hint_idx = 0;
        private uint tick_id = 0;
        private uint hint_id = 0;
        private string[] hints = {
            "The system image is read-only and verified at every boot.",
            "A failed update boots the previous system."
        };

        public InstallerWindow (Sit.Application app, string mode) {
            base (app);
            this.mode = mode;
            if (mode == "key") {
                this.mode = "install";
                make_key = true;
            }
            this.flat = true;
            sel_language = languages[0];
            timezones = load_timezones ();
            sel_timezone = timezone_for (sel_language);

            if (mode == "oobe") {
                seq = { "welcome", "keyboard", "account", "theme", "review", "progress", "done" };
                set_title ("Set up " + os_name ());
            } else {
                seq = { "welcome", "disk", "review", "progress", "done" };
                set_title ((make_key ? "Create a Sinty Key with " : "Install ") + os_name ());
            }
            wizard_count = seq.length - 2;
            set_default_size (940, 680);
            if (mode == "oobe") {
                fullscreen ();
            }

            load_disks ();
            all_disk_name = disk_name;
            all_disk_size = disk_size;
            all_disk_dev = disk_dev;
            all_disk_icons = disk_icons;
            filter_disks ();
            build_ui ();
            go_to (0);

            close_request.connect (() => { stop_timers (); return false; });

            map.connect_after (() => {
                var clock = get_frame_clock ();
                if (clock == null) {
                    GLib.Timeout.add (50, () => { signal_ready (); return GLib.Source.REMOVE; });
                    return;
                }
                ulong handler = 0;
                handler = clock.after_paint.connect (() => {
                    clock.disconnect (handler);
                    signal_ready ();
                });
                queue_draw ();
            });
        }

        private bool _ready_signalled = false;
        private void signal_ready () {
            if (_ready_signalled) return;
            _ready_signalled = true;
            var rt = GLib.Environment.get_variable ("XDG_RUNTIME_DIR");
            if (rt != null && rt != "") {
                try { GLib.FileUtils.set_contents (rt + "/singularity-shell-ready", ""); }
                catch (GLib.Error e) {}
            }
        }


        private string? os_release (string key) {
            try {
                string content;
                if (!FileUtils.get_contents ("/etc/os-release", out content)) return null;
                foreach (string line in content.split ("\n")) {
                    if (line.has_prefix (key + "=")) {
                        return line.substring (key.length + 1).replace ("\"", "").strip ();
                    }
                }
            } catch (Error e) { }
            return null;
        }

        private string os_name () {
            string? n = os_release ("PRETTY_NAME");
            if (n == null || n == "") n = os_release ("NAME");
            return (n == null || n == "") ? "Sinty OS" : n;
        }

        private string vendor_icon_name () {
            string? logo = os_release ("LOGO");
            string? id = os_release ("ID");
            var theme = Sit.IconTheme.get_for_display (Sit.Display.get_default ());
            if (logo != null && logo != "" && theme.has_icon (logo)) return logo;
            if (id != null && id != "" && theme.has_icon (id)) return id;
            if (theme.has_icon ("emblem-singularity")) return "emblem-singularity";
            return "computer-symbolic";
        }

        private string title_for (string name) {
            switch (name) {
                case "welcome":  return "Welcome";
                case "keyboard": return "Keyboard";
                case "disk":     return "Disk";
                case "account":  return "Account";
                case "theme":    return "Appearance";
                case "review":   return "Review";
                default:         return name;
            }
        }


        private void build_ui () {
            stack = new Sit.Stack ();
            stack.hexpand = true;
            stack.vexpand = true;
            stack.transition_type = StackTransitionType.SLIDE_LEFT_RIGHT;
            stack.transition_duration = 220;

            string[] titles = {};
            for (int i = 0; i < wizard_count; i++) titles += title_for (seq[i]);

            island = new StepIsland (titles);
            island.next_clicked.connect (on_next);
            island.back_clicked.connect (() => { if (current > 0) go_to (current - 1); });

            foreach (var name in seq) {
                stack.add_named (build_page (name), name);
            }

            var overlay = new Sit.Overlay ();
            overlay.set_child (stack);

            var close = new Singularity.Widgets.IconButton ("window-close-symbolic", "Close");
            close.halign = Align.END;
            close.valign = Align.START;
            close.margin_top = 10;
            close.margin_end = 12;
            close.clicked.connect (() => this.close ());
            overlay.add_overlay (close);

            overlay.add_overlay (island);

            set_content (overlay);
        }

        private Sit.Widget build_page (string name) {
            switch (name) {
                case "welcome":  return page_welcome ();
                case "keyboard": return page_keyboard ();
                case "disk":     return page_disk ();
                case "account":  return page_account ();
                case "theme":    return page_theme ();
                case "review":   return page_summary ();
                case "progress": return page_install ();
                case "done":     return page_done ();
                default:         return new Box (Orientation.VERTICAL, 0);
            }
        }

        private Sit.Widget shell_page (Sit.Box col, bool center) {
            col.margin_top = 48;
            col.margin_bottom = 120;
            col.margin_start = 16;
            col.margin_end = 16;
            var clamp = new Singularity.Widgets.Clamp (col, 592);
            if (center) clamp.valign = Align.CENTER;
            var scroll = new ScrolledWindow ();
            scroll.hscrollbar_policy = PolicyType.NEVER;
            scroll.hexpand = true;
            scroll.vexpand = true;
            scroll.set_child (clamp);
            return scroll;
        }

        private Sit.Box page_header (string title, string subtitle) {
            var box = new Box (Orientation.VERTICAL, 6);
            box.halign = Align.CENTER;
            box.margin_bottom = 6;
            var t = new Label (title);
            t.add_css_class ("title-1");
            t.wrap = true;
            t.justify = Justification.CENTER;
            box.append (t);
            if (subtitle != "") {
                var s = new Label (subtitle);
                s.add_css_class ("dim-label");
                s.wrap = true;
                s.justify = Justification.CENTER;
                box.append (s);
            }
            return box;
        }


        private Sit.Widget page_welcome () {
            var col = new Box (Orientation.VERTICAL, 18);

            var logo = new Image.from_icon_name (vendor_icon_name ());
            logo.pixel_size = 96;
            logo.halign = Align.CENTER;
            logo.add_css_class ("accent-color");
            col.append (logo);

            string sub = mode == "oobe"
                ? "Language, keyboard, account and appearance."
                : "Install on this computer or on a Sinty Key.";
            col.append (page_header ("Welcome to " + os_name (), sub));

            var g = new PreferencesGroup ();
            var lang_row = new SelectionRow ("Language", languages, sel_language);
            lang_row.selected.connect ((v) => {
                sel_language = v;
                preselect_keyboard ();
                if (!tz_picked && tz_row != null) {
                    sel_timezone = timezone_for (v);
                    tz_row.current_value = sel_timezone;
                }
            });
            g.add_row (lang_row);
            if (mode != "oobe") {
                string[] targets = { "This computer", "A Sinty Key" };
                var target_row = new SelectionRow ("Install on", targets, targets[make_key ? 1 : 0]);
                target_row.selected.connect ((v) => {
                    make_key = v == targets[1];
                    rebuild_disk_page ();
                });
                g.add_row (target_row);
            }
            if (mode == "oobe") {
                tz_row = new SelectionRow ("Time Zone", timezones, sel_timezone);
                tz_row.selected.connect ((v) => {
                    sel_timezone = v;
                    tz_picked = true;
                });
                g.add_row (tz_row);
            }
            col.append (g);

            return shell_page (col, true);
        }

        private Sit.Widget page_keyboard () {
            var col = new Box (Orientation.VERTICAL, 16);
            col.append (page_header ("Keyboard layout",
                "Grouped by language. Try it in the test field."));

            var g = new PreferencesGroup ();

            var list = new Singularity.Widgets.SectionedList ();
            list.margin_top = 6;
            list.margin_bottom = 6;
            list.margin_start = 6;
            list.margin_end = 6;
            kbd_labels = KbdLayouts.populate (list);
            list.selected.connect ((id) => {
                sel_keyboard_id = id;
                sel_keyboard = kbd_labels.has_key (id) ? kbd_labels.get (id) : id;
                if (!kbd_auto) kbd_picked = true;
                refresh_island ();
            });
            kbd_list = list;
            preselect_keyboard ();
            g.add_row (list);
            var wrap = list.get_parent () as Sit.ListBoxRow;
            if (wrap != null) { wrap.activatable = false; wrap.selectable = false; }

            var test_row = new EntryRow ("Test area");
            g.add_row (test_row);

            col.append (g);
            return shell_page (col, false);
        }

        private void filter_disks () {
            disk_name = {};
            disk_size = {};
            disk_dev = {};
            disk_icons = {};
            for (int i = 0; i < all_disk_dev.length; i++) {
                if (make_key && all_disk_icons[i] != "drive-removable-media-usb") continue;
                disk_name += all_disk_name[i];
                disk_size += all_disk_size[i];
                disk_dev += all_disk_dev[i];
                disk_icons += all_disk_icons[i];
            }
        }

        private void rebuild_disk_page () {
            sel_disk = -1;
            filter_disks ();
            disk_btns = {};
            disk_checks = {};
            var old = stack.get_child_by_name ("disk");
            if (old != null) stack.remove (old);
            stack.add_named (build_page ("disk"), "disk");
            set_title ((make_key ? "Create a Sinty Key with " : "Install ") + os_name ());
            refresh_island ();
        }

        private Sit.Widget page_disk () {
            var col = new Box (Orientation.VERTICAL, 18);
            if (make_key) {
                col.append (page_header ("Choose the drive for your Sinty Key",
                    "The Key holds the system and your encrypted files, and starts any computer with your PIN. Erases the drive."));
            } else {
                col.append (page_header ("Where to install",
                    "A verified, read-only system image on the entire disk. Erases the disk."));
            }

            var fb = new FlowBox ();
            fb.selection_mode = SelectionMode.NONE;
            fb.homogeneous = true;
            fb.column_spacing = 14;
            fb.row_spacing = 14;
            fb.halign = Align.CENTER;
            fb.max_children_per_line = 3;
            for (int i = 0; i < disk_name.length; i++) fb.append (make_disk_card (i));
            col.append (fb);

            if (disk_name.length == 0 && make_key) {
                var empty = new Singularity.Widgets.StatusPage ();
                empty.icon_name = "drive-removable-media-symbolic";
                empty.title = "No USB drive found";
                empty.description = "Connect a USB drive, then choose A Sinty Key again on the first page.";
                empty.vexpand = true;
                col.append (empty);
            } else if (disk_name.length == 0) {
                var empty = new Singularity.Widgets.StatusPage ();
                empty.icon_name = "drive-harddisk-symbolic";
                empty.title = "No disk found";
                empty.description = "Check that the disk is connected and enabled in the firmware settings, then restart the installer.";
                empty.vexpand = true;
                col.append (empty);
            }

            disk_warning = new Label ("");
            disk_warning.add_css_class ("dim-label");
            disk_warning.add_css_class ("caption");
            disk_warning.halign = Align.CENTER;
            disk_warning.visible = false;
            col.append (disk_warning);

            return shell_page (col, false);
        }

        private Sit.Widget make_disk_card (int i) {
            var btn = new Button ();
            btn.add_css_class ("disk-card");
            btn.set_size_request (170, 170);

            var box = new Box (Orientation.VERTICAL, 8);
            box.margin_top = 14;
            box.margin_bottom = 12;
            box.margin_start = 12;
            box.margin_end = 12;

            var img = new Image ();
            img.pixel_size = 56;
            img.halign = Align.CENTER;
            img.set_from_icon_name (icon_or ({ disk_icons[i] }, "drive-harddisk"));
            box.append (img);

            var name_lbl = new Label (disk_name[i]);
            name_lbl.halign = Align.CENTER;
            name_lbl.ellipsize = Pango.EllipsizeMode.END;
            name_lbl.max_width_chars = 14;
            box.append (name_lbl);

            var size_lbl = new Label (disk_size[i]);
            size_lbl.add_css_class ("dim-label");
            size_lbl.add_css_class ("caption");
            size_lbl.halign = Align.CENTER;
            box.append (size_lbl);

            btn.set_child (box);

            var check = new Image.from_icon_name ("object-select-symbolic");
            check.halign = Align.END;
            check.valign = Align.START;
            check.margin_top = 8;
            check.margin_end = 8;
            check.add_css_class ("accent-color");
            check.visible = false;

            var ov = new Overlay ();
            ov.set_child (btn);
            ov.add_overlay (check);

            btn.clicked.connect (() => select_disk (i));
            disk_btns += btn;
            disk_checks += check;

            var fbi = new FlowBoxChild ();
            fbi.add_css_class ("disk-card-child");
            fbi.focusable = false;
            fbi.set_child (ov);
            return fbi;
        }

        private void select_disk (int idx) {
            sel_disk = idx;
            for (int i = 0; i < disk_btns.length; i++) {
                if (i == idx) disk_btns[i].add_css_class ("selected");
                else disk_btns[i].remove_css_class ("selected");
                disk_checks[i].visible = (i == idx);
            }
            disk_warning.label = "Erases all data on %s.".printf (disk_name[idx]);
            disk_warning.visible = true;
            refresh_island ();
        }

        private Sit.Widget page_theme () {
            var col = new Box (Orientation.VERTICAL, 18);
            col.append (page_header ("Choose your look",
                "Dual pairs a dark shell with light apps. Changeable later in Settings."));

            var fb = new FlowBox ();
            fb.selection_mode = SelectionMode.NONE;
            fb.homogeneous = true;
            fb.column_spacing = 14;
            fb.row_spacing = 14;
            fb.halign = Align.CENTER;
            fb.max_children_per_line = 3;
            theme_btns = {};
            theme_checks = {};
            string[] toks = { "light", "dual", "dark" };
            string[] labels = { "Light", "Dual", "Dark" };
            for (int i = 0; i < toks.length; i++)
                fb.append (make_theme_card (i, toks[i], labels[i]));
            col.append (fb);

            return shell_page (col, true);
        }

        private Sit.Widget make_theme_card (int i, string tok, string label) {
            var btn = new Button ();
            btn.add_css_class ("disk-card");
            btn.set_size_request (210, 190);

            var box = new Box (Orientation.VERTICAL, 8);
            box.margin_top = 12;
            box.margin_bottom = 12;
            box.margin_start = 12;
            box.margin_end = 12;

            var preview = new Singularity.Widgets.ThemePreview (tok != "light", tok == "dark");
            preview.hexpand = true;
            box.append (preview);

            var name_lbl = new Label (label);
            name_lbl.halign = Align.CENTER;
            box.append (name_lbl);

            btn.set_child (box);

            var check = new Image.from_icon_name ("object-select-symbolic");
            check.halign = Align.END;
            check.valign = Align.START;
            check.margin_top = 8;
            check.margin_end = 8;
            check.add_css_class ("accent-color");
            check.visible = (tok == sel_theme);

            var ov = new Overlay ();
            ov.set_child (btn);
            ov.add_overlay (check);

            btn.clicked.connect (() => select_theme (i, tok));
            theme_btns += btn;
            theme_checks += check;
            if (tok == sel_theme) btn.add_css_class ("selected");

            var fbi = new FlowBoxChild ();
            fbi.add_css_class ("disk-card-child");
            fbi.focusable = false;
            fbi.set_child (ov);
            return fbi;
        }

        private void select_theme (int idx, string tok) {
            sel_theme = tok;
            for (int i = 0; i < theme_btns.length; i++) {
                if (i == idx) theme_btns[i].add_css_class ("selected");
                else theme_btns[i].remove_css_class ("selected");
                theme_checks[i].visible = (i == idx);
            }
            refresh_island ();
        }

        private Sit.Widget page_account () {
            var col = new Box (Orientation.VERTICAL, 18);
            col.append (page_header ("Create your account",
                ""));

            bool pin = Singularity.Runtime.is_sinty_os ();
            account_group = new PreferencesGroup ("Account", "");
            name_row = new EntryRow ("Full name");
            user_row = new EntryRow ("Username");
            pass_row = new PasswordRow (pin && !has_tpm () ? "Passphrase (12+ characters)" : secret_title ());
            confirm_row = new PasswordRow ("Confirm " + secret_name ());
            account_group.add_row (name_row);
            account_group.add_row (user_row);
            account_group.add_row (pass_row);
            account_group.add_row (confirm_row);
            col.append (account_group);

            var picker = build_avatar_picker ();
            if (picker != null) col.append (picker);

            var sys_group = new PreferencesGroup ("System");
            host_row = new EntryRow ("Computer name");
            host_row.text = "sinty";
            login_row = new SwitchRow ("Require my " + secret_name () + " to log in", null, true);
            sys_group.add_row (host_row);
            sys_group.add_row (login_row);
            col.append (sys_group);

            name_row.entry_changed.connect (() => {
                if (!user_edited) {
                    syncing_user = true;
                    user_row.text = slugify (name_row.text);
                    syncing_user = false;
                }
                validate_account ();
            });
            user_row.entry_changed.connect (() => {
                if (!syncing_user) user_edited = user_row.text != "";
                validate_account ();
            });
            pass_row.entry_changed.connect (validate_account);
            confirm_row.entry_changed.connect (validate_account);

            return shell_page (col, false);
        }

        private Sit.Widget? build_avatar_picker () {
            string dir = "/usr/share/singularity/avatars";
            var ids = new Gee.ArrayList<string> ();
            try {
                var en = File.new_for_path (dir).enumerate_children (
                    "standard::name", FileQueryInfoFlags.NONE);
                FileInfo fi;
                while ((fi = en.next_file ()) != null) {
                    var nm = fi.get_name ();
                    if (nm.has_suffix (".png"))
                        ids.add (nm.substring (0, nm.length - 4));
                }
            } catch (Error e) {
                return null;
            }
            if (ids.size == 0) return null;
            ids.sort ();

            var box = new Box (Orientation.VERTICAL, 8);
            var label = new Label ("Picture");
            label.halign = Align.START;
            label.add_css_class ("dim-label");
            box.append (label);

            var flow = new FlowBox ();
            flow.selection_mode = SelectionMode.NONE;
            flow.max_children_per_line = (uint) ids.size;
            flow.column_spacing = 14;
            flow.row_spacing = 14;
            flow.halign = Align.START;

            avatar_widgets = new Gee.ArrayList<Avatar> ();
            foreach (var id in ids) {
                string aid = id;
                var av = new Avatar (60);
                av.set_from_file (dir + "/" + aid + ".png");
                av.set_cursor_from_name ("pointer");
                av.set_data<string> ("aid", aid);
                var click = new GestureClick ();
                click.released.connect (() => { select_avatar (aid); });
                av.add_controller (click);
                avatar_widgets.add (av);
                flow.append (av);
            }

            add_avatar = new Avatar (60);
            add_avatar.add_mode = true;
            add_avatar.set_cursor_from_name ("pointer");
            var add_click = new GestureClick ();
            add_click.released.connect (() => { pick_custom_avatar (); });
            add_avatar.add_controller (add_click);
            flow.append (add_avatar);

            box.append (flow);
            select_avatar (ids.get (0));
            return box;
        }

        private void select_avatar (string id) {
            sel_avatar = id;
            sel_avatar_custom = "";
            if (add_avatar != null) add_avatar.selected = false;
            if (avatar_widgets == null) return;
            foreach (var av in avatar_widgets)
                av.selected = (av.get_data<string> ("aid") == id);
        }

        private void pick_custom_avatar () {
            var dialog = new Sit.FileDialog ();
            dialog.title = "Choose Picture";
            var filter = new Sit.FileFilter ();
            filter.name = "Images";
            filter.add_mime_type ("image/png");
            filter.add_mime_type ("image/jpeg");
            filter.add_mime_type ("image/webp");
            var filters = new GLib.ListStore (typeof (Sit.FileFilter));
            filters.append (filter);
            dialog.filters = filters;
            var win = this.get_root () as Sit.Window;
            dialog.open.begin (win, null, (obj, res) => {
                try {
                    var file = dialog.open.end (res);
                    if (file != null && file.get_path () != null) {
                        sel_avatar = "";
                        sel_avatar_custom = file.get_path ();
                        foreach (var av in avatar_widgets) av.selected = false;
                        if (add_avatar != null) add_avatar.selected = true;
                    }
                } catch (Error e) {
                }
            });
        }

        private string slugify (string s) {
            var sb = new StringBuilder ();
            string lower = s.down ();
            int idx = 0;
            unichar c;
            while (lower.get_next_char (ref idx, out c)) {
                if (c.isalnum ()) sb.append_unichar (c);
            }
            return sb.str;
        }

        // A TPM gives a hardware-throttled lockout, so a short PIN is safe. Without one,
        // sintykey provisions at the software tier (Argon2id) and refuses a short secret:
        // it needs a passphrase of at least 12 characters.
        private string secret_name () {
            if (!Singularity.Runtime.is_sinty_os ()) return "password";
            return has_tpm () ? "PIN" : "passphrase";
        }

        private string secret_title () {
            string n = secret_name ();
            return n == "PIN" ? n : n.substring (0, 1).up () + n.substring (1);
        }

        private bool has_tpm () {
            string tier;
            try {
                if (GLib.FileUtils.get_contents ("/run/sinty-key/tier", out tier))
                    return tier.has_prefix ("tpm");
            } catch (GLib.FileError e) {
            }
            return GLib.FileUtils.test ("/dev/tpmrm0", GLib.FileTest.EXISTS)
                || GLib.FileUtils.test ("/dev/tpm0", GLib.FileTest.EXISTS);
        }

        // On Sinty OS with no TPM the secret must be a 12+ char passphrase, so first-boot
        // provisioning cannot fail on it. Everywhere else any non-empty secret is fine.
        private int secret_min () {
            return (Singularity.Runtime.is_sinty_os () && !has_tpm ()) ? 12 : 1;
        }

        private bool account_valid () {
            return user_row != null
                && user_row.text.strip () != ""
                && pass_row.text.length >= secret_min ()
                && pass_row.text == confirm_row.text;
        }

        private void validate_account () {
            if (confirm_row.text != "" && pass_row.text != confirm_row.text)
                account_group.description = Singularity.Runtime.is_sinty_os ()
                    ? "The PINs do not match." : "The passwords do not match.";
            else if (Singularity.Runtime.is_sinty_os () && !has_tpm () && pass_row.text.length > 0 && pass_row.text.length < 12)
                account_group.description = "No TPM 2.0 on this device: use a passphrase of at least 12 characters.";
            else if (Singularity.Runtime.is_sinty_os () && !has_tpm ())
                account_group.description = "No TPM 2.0: you sign in with this passphrase (12+ characters).";
            else
                account_group.description = "";
            refresh_island ();
        }

        private Sit.Widget page_summary () {
            var col = new Box (Orientation.VERTICAL, 18);
            col.append (page_header ("Review",
                ""));

            summary_group = new PreferencesGroup ();
            col.append (summary_group);

            var note = new Label ("Demo mode: a simulation that changes nothing.");
            note.add_css_class ("dim-label");
            note.add_css_class ("caption");
            note.wrap = true;
            note.justify = Justification.CENTER;
            note.visible = !applying_real ();
            col.append (note);

            return shell_page (col, false);
        }

        private void build_summary () {
            summary_group.clear ();
            if (mode == "oobe") {
                string user = user_row.text.strip ();
                if (user == "") user = "(not set)";
                summary_group.add_row (new ActionRow ("Language", sel_language,
                    icon_or ({ "preferences-desktop-locale-symbolic" }, "dialog-information-symbolic")));
                summary_group.add_row (new ActionRow ("Keyboard",
                    sel_keyboard == "" ? "English (US)" : sel_keyboard,
                    icon_or ({ "input-keyboard-symbolic" }, "emblem-system-symbolic")));
                summary_group.add_row (new ActionRow ("User", user,
                    icon_or ({ "avatar-default-symbolic", "system-users-symbolic" }, "user-home-symbolic")));
                summary_group.add_row (new ActionRow ("Time Zone", sel_timezone,
                    icon_or ({ "preferences-system-time-symbolic" }, "alarm-symbolic")));
                summary_group.add_row (new ActionRow ("Computer name", host_row.text,
                    icon_or ({ "computer-symbolic" }, "network-server-symbolic")));
                summary_group.add_row (new ActionRow ("Login",
                    login_row.active ? secret_title () + " required" : "Automatic",
                    icon_or ({ "system-lock-screen-symbolic" }, "dialog-password-symbolic")));
                summary_group.add_row (new ActionRow ("Appearance",
                    sel_theme == "light" ? "Light" : (sel_theme == "dark" ? "Dark" : "Dual"),
                    icon_or ({ "preferences-desktop-appearance-symbolic" }, "preferences-desktop-wallpaper-symbolic")));
            } else {
                string disk = sel_disk >= 0
                    ? "%s (%s)  will be erased".printf (disk_name[sel_disk], disk_size[sel_disk])
                    : "(none)";
                summary_group.add_row (new ActionRow ("Language", sel_language,
                    icon_or ({ "preferences-desktop-locale-symbolic" }, "dialog-information-symbolic")));
                summary_group.add_row (new ActionRow (make_key ? "Sinty Key" : "Disk", disk,
                    icon_or ({ make_key ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic" }, "drive-harddisk-symbolic")));
            }
        }

        private string icon_or (string[] candidates, string fallback) {
            var t = Sit.IconTheme.get_for_display (Sit.Display.get_default ());
            foreach (var c in candidates) if (t.has_icon (c)) return c;
            return fallback;
        }

        private Sit.Widget page_install () {
            var col = new Box (Orientation.VERTICAL, 22);
            col.margin_start = 16;
            col.margin_end = 16;

            ring = new Singularity.Widgets.CircularProgress (148);
            ring.add_css_class ("accent-color");
            ring.halign = Align.CENTER;
            ring.fraction = 0.0;
            ring.label = "0%";
            col.append (ring);

            install_status = new Label ("Getting ready");
            install_status.add_css_class ("title-2");
            col.append (install_status);

            install_hint = new Label (hints[0]);
            install_hint.add_css_class ("dim-label");
            install_hint.wrap = true;
            install_hint.justify = Justification.CENTER;
            col.append (install_hint);

            var clamp = new Singularity.Widgets.Clamp (col, 592);
            clamp.valign = Align.CENTER;
            return clamp;
        }

        private Sit.Widget page_done () {
            var page = new Singularity.Widgets.StatusPage ();
            page.icon_name = "object-select-symbolic";
            if (mode == "oobe") {
                string user = user_row != null ? user_row.text.strip () : "";
                page.title = user != "" ? "You're all set, %s".printf (user) : "You're all set";
                page.description = "";
            } else {
                page.title = os_name () + " is ready";
                page.description = "Restart and remove the install media.";
            }

            var actions = new Box (Orientation.HORIZONTAL, 10);
            actions.halign = Align.CENTER;
            actions.margin_top = 8;
            var primary = new Button.with_label (mode == "oobe" ? "Start using " + os_name () : "Restart now");
            primary.add_css_class ("suggested-action");
            primary.clicked.connect (() => {
                if (applying_real ()) reboot_system ();
                else this.close ();
            });
            actions.append (primary);

            var content = new Box (Orientation.VERTICAL, 12);
            content.halign = Align.CENTER;
            string rec = read_recovery_code ();
            if (rec != "") {
                var rtitle = new Label ("Your recovery key");
                rtitle.add_css_class ("title-3");
                var rlabel = new Label (rec);
                rlabel.add_css_class ("title-2");
                rlabel.selectable = true;
                var rnote = new Label ("Write it down. It is the only way to your data without your " + secret_name () + ".");
                rnote.add_css_class ("dim-label");
                rnote.wrap = true;
                rnote.justify = Justification.CENTER;
                content.append (rtitle);
                content.append (rlabel);
                content.append (rnote);
                content.append (security_key_box ());
                content.append (bring_home_box ());
            }
            content.append (actions);
            page.child = content;

            return page;
        }

        private Sit.Widget security_key_box () {
            var box = new Box (Orientation.VERTICAL, 6);
            box.margin_top = 12;
            box.halign = Align.CENTER;
            var title = new Label ("Security key");
            title.add_css_class ("title-3");
            var note = new Label ("With a FIDO2 security key, signing in requires a touch on the key and your " + secret_name () + ". Add a spare later in Settings.");
            note.add_css_class ("dim-label");
            note.wrap = true;
            note.max_width_chars = 60;
            note.justify = Justification.CENTER;
            var key_pin = new PasswordRow ("Security key PIN, if it has one");
            var add = new Button.with_label ("Add a Security Key");
            add.halign = Align.CENTER;
            var status = new Label ("");
            status.add_css_class ("dim-label");
            status.wrap = true;
            status.justify = Justification.CENTER;
            status.visible = false;
            add.clicked.connect (() => add_security_key.begin (add, key_pin, status));
            box.append (title);
            box.append (note);
            box.append (key_pin);
            box.append (add);
            box.append (status);
            return box;
        }

        private Sit.Widget bring_home_box () {
            var box = new Box (Orientation.VERTICAL, 6);
            box.margin_top = 12;
            box.halign = Align.CENTER;
            var title = new Label ("Bring your home");
            title.add_css_class ("title-3");
            var note = new Label ("Insert the Sinty Key with your home and enter its PIN. Files and settings are copied here and verified.");
            note.add_css_class ("dim-label");
            note.wrap = true;
            note.max_width_chars = 60;
            note.justify = Justification.CENTER;
            var pin = new PasswordRow ("PIN of the Key");
            var go = new Button.with_label ("Bring My Home");
            go.halign = Align.CENTER;
            var status = new Label ("");
            status.add_css_class ("dim-label");
            status.wrap = true;
            status.justify = Justification.CENTER;
            status.visible = false;
            go.clicked.connect (() => bring_home.begin (go, pin, status));
            box.append (title);
            box.append (note);
            box.append (pin);
            box.append (go);
            box.append (status);
            return box;
        }

        private async void bring_home (Button go, PasswordRow pin, Label status) {
            const string KEYD = "dev.sinty.Key1";
            const string KEYD_PATH = "/dev/sinty/Key1";
            string user = user_row.text.strip ();
            if (pin.text == "" || user == "") return;
            go.sensitive = false;
            status.visible = true;
            status.label = "Looking for your Sinty Key…";
            uint sub = 0;
            DBusConnection? bus = null;
            try {
                bus = yield Bus.get (BusType.SYSTEM);
                var reply = yield bus.call (KEYD, KEYD_PATH, "org.freedesktop.DBus.Properties", "Get",
                    new Variant ("(ss)", KEYD, "Present"), new VariantType ("(v)"), DBusCallFlags.NONE, -1);
                var present = reply.get_child_value (0).get_variant ();
                if (present.n_children () == 0) {
                    status.label = "Insert your Sinty Key and try again.";
                    go.sensitive = true;
                    return;
                }
                string device = present.get_child_value (0).get_child_value (0).get_string ();
                status.label = "Opening the Key…";
                var opened = yield bus.call (KEYD, KEYD_PATH, KEYD, "Open", new Variant ("(ss)", device, pin.text),
                    new VariantType ("(ss)"), DBusCallFlags.NONE, 120000);
                string root = opened.get_child_value (0).get_string ();
                status.label = "Copying your home…";
                sub = bus.signal_subscribe (KEYD, KEYD, "Progress", KEYD_PATH, null, DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
                    if (!args.is_of_type (new VariantType ("(su)")) || args.get_child_value (0).get_string () != root) return;
                    uint pct = args.get_child_value (1).get_uint32 ();
                    status.label = pct < 70 ? "Copying your home… %u%%".printf (pct * 100 / 70) : "Checking every file… %u%%".printf ((pct - 70) * 100 / 30);
                });
                yield bus.call (KEYD, KEYD_PATH, KEYD, "MoveHome", new Variant ("(sss)", root, user, "from-key"),
                    null, DBusCallFlags.NONE, int.MAX);
                yield bus.call (KEYD, KEYD_PATH, KEYD, "Lock", new Variant ("(s)", root), null, DBusCallFlags.NONE, -1);
                status.label = "Home copied. The Key keeps its copy until you delete it in Settings.";
                pin.visible = false;
                go.visible = false;
            } catch (Error e) {
                DBusError.strip_remote_error (e);
                status.label = e.message;
                go.sensitive = true;
            }
            if (sub != 0 && bus != null) bus.signal_unsubscribe (sub);
        }

        private static string security_key_message (string output) {
            string[] codes = {
                "security-key-absent", "Insert the security key and try again.",
                "security-key-untouched", "Security key not touched in time.",
                "security-key-pin-required", "This security key has a PIN. Enter it too.",
                "security-key-pin-invalid", "Wrong security key PIN.",
                "security-key-pin-blocked", "The security key PIN is blocked.",
                "security-key-unsupported", "This security key does not support the hmac-secret extension.",
                "security-key-exists", "This security key is already registered."
            };
            for (int i = 0; i < codes.length; i += 2) {
                if (codes[i] in output) return codes[i + 1];
            }
            return "Couldn't add the security key.";
        }

        private async void add_security_key (Button add, PasswordRow key_pin, Label status) {
            unowned Posix.Passwd? pw = Posix.getpwnam (user_row.text.strip ());
            if (pw == null) return;
            add.sensitive = false;
            status.visible = true;
            status.label = "Insert the security key and touch it when it blinks, up to twice…";
            try {
                var launcher = new GLib.SubprocessLauncher (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDERR_PIPE);
                var proc = launcher.spawnv ({ "/usr/bin/sintykey", "add-security-key", "--uid", ((uint) pw.pw_uid).to_string (), "--name", "Security Key" });
                string? err;
                yield proc.communicate_utf8_async (pass_row.text + "\n" + key_pin.text + "\n", null, null, out err);
                if (proc.get_if_exited () && proc.get_exit_status () == 0) {
                    status.label = "Security key added.";
                    key_pin.visible = false;
                    add.visible = false;
                    return;
                }
                status.label = security_key_message (err ?? "");
            } catch (Error e) {
                status.label = e.message;
            }
            add.sensitive = true;
        }

        private string read_recovery_code () {
            if (mode != "oobe" || !Singularity.Runtime.is_sinty_os ()) return "";
            try {
                string data;
                if (FileUtils.get_contents ("/run/sinty-recovery-code", out data))
                    return data.strip ();
            } catch (Error e) { }
            return "";
        }


        private void on_next () {
            if (current < wizard_count) go_to (current + 1);
        }

        private void go_to (int index) {
            current = index;
            string name = seq[index];
            bool wizard = index < wizard_count;
            island.visible = wizard;
            if (wizard) island.step = index;

            if (name == "review") build_summary ();
            // The recovery code is written by run_firstboot_if_real (provision) only when
            // the wizard reaches the end; page_done was pre-built at startup with an empty
            // /run/sinty-recovery-code. Rebuild it here so it shows the freshly-staged code.
            if (name == "done") rebuild_done ();

            stack.set_visible_child_name (name);
            refresh_island ();

            if (name == "progress") start_apply ();
        }

        private void rebuild_done () {
            var old = stack.get_child_by_name ("done");
            if (old != null) stack.remove (old);
            stack.add_named (build_page ("done"), "done");
        }

        private void refresh_island () {
            string name = seq[current];
            island.back_visible = current >= 1 && current < wizard_count;
            if (name == "welcome") island.next_label = "Get started";
            else if (name == "review") island.next_label = (mode == "oobe") ? "Finish setup" : (make_key ? "Create Sinty Key" : "Install Sinty OS");
            else island.next_label = "Next";
            island.next_enabled = step_valid (name);
        }

        private bool step_valid (string name) {
            if (name == "disk") return sel_disk >= 0;
            if (name == "account") return account_valid ();
            return true;
        }


        private string locale_for (string lang) {
            if (lang.has_prefix ("Italiano")) return "it_IT.UTF-8";
            if (lang.has_prefix ("Espanol")) return "es_ES.UTF-8";
            if (lang.has_prefix ("Francais")) return "fr_FR.UTF-8";
            if (lang.has_prefix ("Deutsch")) return "de_DE.UTF-8";
            if (lang.has_prefix ("Portugues")) return "pt_BR.UTF-8";
            return "en_US.UTF-8";
        }

        private static string[] load_timezones () {
            var zones = new Gee.ArrayList<string> ();
            try {
                string content;
                FileUtils.get_contents ("/usr/share/zoneinfo/zone1970.tab", out content);
                foreach (var line in content.split ("\n")) {
                    if (line.has_prefix ("#") || line.strip () == "") continue;
                    string[] cols = line.split ("\t");
                    if (cols.length >= 3 && !zones.contains (cols[2])) zones.add (cols[2]);
                }
            } catch (Error e) { }
            zones.sort ((a, b) => strcmp (a, b));
            if (!zones.contains ("UTC")) zones.insert (0, "UTC");
            return zones.to_array ();
        }

        private string timezone_for (string lang) {
            string tz = "UTC";
            if (lang.has_prefix ("Italiano")) tz = "Europe/Rome";
            else if (lang.has_prefix ("Espanol")) tz = "Europe/Madrid";
            else if (lang.has_prefix ("Francais")) tz = "Europe/Paris";
            else if (lang.has_prefix ("Deutsch")) tz = "Europe/Berlin";
            else if (lang.has_prefix ("Portugues")) tz = "America/Sao_Paulo";
            else if (lang.has_prefix ("English")) tz = "America/New_York";
            foreach (var z in timezones) if (z == tz) return tz;
            return "UTC";
        }

        private string layout_for (string lang) {
            if (lang.has_prefix ("Italiano")) return "it";
            if (lang.has_prefix ("Espanol")) return "es";
            if (lang.has_prefix ("Francais")) return "fr";
            if (lang.has_prefix ("Deutsch")) return "de";
            if (lang.has_prefix ("Portugues")) return "br";
            return "us";
        }

        private void preselect_keyboard () {
            if (kbd_picked || kbd_list == null) return;
            kbd_auto = true;
            kbd_list.select (layout_for (sel_language));
            kbd_auto = false;
        }

        private string keymap_for (string id) {
            if (id == "") return "us";
            int plus = id.index_of ("+");
            return plus > 0 ? id.substring (0, plus) : id;
        }

        private void reboot_system () {
            try { GLib.Process.spawn_command_line_sync ("sync"); } catch (Error e) {}
            string[] verbs = { "reboot", "systemctl reboot", "loginctl reboot" };
            foreach (unowned string verb in verbs) {
                try {
                    string[] argv;
                    GLib.Shell.parse_argv (verb, out argv);
                    new Subprocess.newv (argv, SubprocessFlags.NONE);
                    return;
                } catch (Error e) {
                    warning ("reboot via %s failed: %s", verb, e.message);
                }
            }
            this.close ();
        }

        // Run atom-firstboot without ever blocking the GTK thread. communicate_utf8 (the old
        // synchronous call) froze the whole UI while the backend ran, so a backend that hung
        // (e.g. a step waiting on a service that is not up) locked the OOBE with no way out and
        // the user never reached the desktop. Mirror run_install_real: spawn, hand the PIN over
        // stdin asynchronously, animate the ring meanwhile, advance only on real success, show a
        // failure state otherwise, and force-kill after a timeout so a hung backend cannot wedge.
        private void run_firstboot_if_real () {
            if (mode != "oobe") return;
            if (GLib.Environment.get_variable ("ATOM_OOBE_APPLY") != "1") {
                simulate_progress ();
                return;
            }
            GLib.Subprocess proc;
            try {
                var launcher = new GLib.SubprocessLauncher (
                    SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDERR_MERGE);
                launcher.setenv ("OOBE_USERNAME", user_row.text.strip (), true);
                launcher.setenv ("OOBE_FULLNAME", name_row.text.strip (), true);
                launcher.setenv ("OOBE_HOSTNAME", host_row.text.strip (), true);
                launcher.setenv ("OOBE_LOCALE", locale_for (sel_language), true);
                launcher.setenv ("OOBE_TIMEZONE", sel_timezone, true);
                launcher.setenv ("OOBE_KEYMAP", keymap_for (sel_keyboard_id), true);
                launcher.setenv ("OOBE_AUTOLOGIN", login_row.active ? "0" : "1", true);
                launcher.setenv ("OOBE_AVATAR", sel_avatar, true);
                launcher.setenv ("OOBE_AVATAR_CUSTOM", sel_avatar_custom, true);
                launcher.setenv ("OOBE_THEME", sel_theme, true);
                proc = launcher.spawnv ({ "atom-firstboot" });
            } catch (Error e) {
                stop_timers ();
                install_status.label = "Setup failed";
                install_hint.label = e.message;
                warning ("firstboot backend failed to start: %s", e.message);
                return;
            }

            progress = 0.05;
            ring.fraction = progress;
            ring.label = "5%";
            set_stage (progress);
            tick_id = Timeout.add (120, () => {
                if (progress < 0.9) {
                    progress += 0.01;
                    ring.fraction = progress;
                    ring.label = "%d%%".printf ((int) (progress * 100));
                    set_stage (progress);
                }
                return true;
            });

            // Cap the backend: if it does not finish in time, kill it so the callback below runs
            // with a failure instead of the UI spinning forever.
            uint fb_timeout = Timeout.add_seconds (90, () => {
                proc.force_exit ();
                return false;
            });

            proc.communicate_utf8_async.begin (pass_row.text, null, (o, r) => {
                if (fb_timeout != 0) { Source.remove (fb_timeout); fb_timeout = 0; }
                bool ok = false;
                try {
                    proc.communicate_utf8_async.end (r, null, null);
                    ok = proc.get_successful ();
                } catch (Error e) {
                    warning ("firstboot backend failed: %s", e.message);
                }
                if (tick_id != 0) { Source.remove (tick_id); tick_id = 0; }
                if (ok) {
                    progress = 1.0;
                    ring.fraction = 1.0;
                    ring.label = "100%";
                    set_stage (1.0);
                    Timeout.add (700, () => { go_to (seq.length - 1); return false; });
                } else {
                    stop_timers ();
                    install_status.label = "Setup failed";
                }
            });
        }

        private bool install_apply_real () {
            return GLib.Environment.get_variable ("ATOM_INSTALL_APPLY") == "1";
        }

        private bool applying_real () {
            return mode == "oobe"
                ? GLib.Environment.get_variable ("ATOM_OOBE_APPLY") == "1"
                : install_apply_real ();
        }

        private static string read_first_line (string path) {
            try {
                string c;
                if (FileUtils.get_contents (path, out c)) {
                    int nl = c.index_of ("\n");
                    return (nl >= 0 ? c.substring (0, nl) : c).strip ();
                }
            } catch (Error e) { }
            return "";
        }

        private static string[] mount_sources () {
            string[] out_sources = {};
            try {
                string content;
                FileUtils.get_contents ("/proc/self/mountinfo", out content);
                foreach (var line in content.split ("\n")) {
                    int sep = line.index_of (" - ");
                    if (sep < 0) continue;
                    string[] head = line.substring (0, sep).split (" ");
                    string[] tail = line.substring (sep + 3).split (" ");
                    if (head.length < 5 || tail.length < 2) continue;
                    out_sources += head[4] + "\t" + tail[1];
                }
            } catch (Error e) { }
            return out_sources;
        }

        private static string? device_of_path (string path, string[] sources) {
            string best = "";
            string? dev = null;
            foreach (var entry in sources) {
                string[] parts = entry.split ("\t", 2);
                string point = parts[0];
                bool under = path == point || path.has_prefix (point == "/" ? "/" : point + "/");
                if (under && point.length >= best.length && parts[1].has_prefix ("/dev/")) {
                    best = point;
                    dev = parts[1];
                }
            }
            return dev;
        }

        private static void collect_disks (string name, string[] sources, Gee.HashSet<string> disks, int depth) {
            if (depth > 8) return;
            string sys = "/sys/class/block/" + name;
            if (name.has_prefix ("loop")) {
                string backing = read_first_line ("/sys/block/" + name + "/loop/backing_file");
                if (backing == "") return;
                string? dev = device_of_path (backing, sources);
                if (dev != null) collect_disks (GLib.Path.get_basename (dev), sources, disks, depth + 1);
                return;
            }
            try {
                var slaves = Dir.open (sys + "/slaves", 0);
                string? s;
                bool any = false;
                while ((s = slaves.read_name ()) != null) {
                    any = true;
                    collect_disks (s, sources, disks, depth + 1);
                }
                if (any) return;
            } catch (Error e) { }
            if (FileUtils.test (sys + "/partition", FileTest.EXISTS)) {
                try {
                    string real = FileUtils.read_link (sys);
                    disks.add (GLib.Path.get_basename (GLib.Path.get_dirname (GLib.Path.build_filename ("/sys/class/block", real))));
                } catch (Error e) { }
            } else {
                disks.add (name);
            }
        }

        private static Gee.HashSet<string> disks_in_use () {
            var disks = new Gee.HashSet<string> ();
            var sources = mount_sources ();
            foreach (var entry in sources) {
                string dev = entry.split ("\t", 2)[1];
                if (!dev.has_prefix ("/dev/")) continue;
                collect_disks (GLib.Path.get_basename (dev), sources, disks, 0);
            }
            return disks;
        }

        private void load_disks () {
            if (!install_apply_real ()) {
                disk_name  = { "Samsung SSD 980 PRO", "WDC WD10EZEX", "SanDisk Ultra USB" };
                disk_size  = { "512 GB", "1.0 TB", "32 GB" };
                disk_dev   = { "/dev/nvme0n1", "/dev/sda", "/dev/sdb" };
                disk_icons = { "drive-harddisk-solidstate", "drive-harddisk", "drive-removable-media-usb" };
                return;
            }
            try {
                var in_use = disks_in_use ();
                var dir = Dir.open ("/sys/block", 0);
                string[] names = {};
                string? e;
                while ((e = dir.read_name ()) != null) names += e;
                foreach (var dev in names) {
                    if (dev.has_prefix ("loop") || dev.has_prefix ("ram") || dev.has_prefix ("sr")
                        || dev.has_prefix ("zram") || dev.has_prefix ("dm-") || dev.has_prefix ("md")) continue;
                    if (in_use.contains (dev)) continue;
                    string b = "/sys/block/" + dev;
                    int64 sectors = int64.parse (read_first_line (b + "/size"));
                    if (sectors <= 0) continue;
                    string model = read_first_line (b + "/device/model");
                    string rot = read_first_line (b + "/queue/rotational");
                    string rm = read_first_line (b + "/removable");
                    disk_dev   += "/dev/" + dev;
                    disk_name  += model != "" ? model : dev;
                    disk_size  += GLib.format_size (sectors * 512);
                    disk_icons += rm == "1" ? "drive-removable-media-usb"
                                  : rot == "0" ? "drive-harddisk-solidstate" : "drive-harddisk";
                }
            } catch (Error err) {
                warning ("disk scan: %s", err.message);
            }
        }

        private void start_apply () {
            progress = 0.0;
            hint_idx = 0;
            ring.fraction = 0.0;
            ring.label = "0%";
            set_stage (0.0);

            hint_id = Timeout.add (3400, () => {
                hint_idx = (hint_idx + 1) % hints.length;
                install_hint.label = hints[hint_idx];
                return true;
            });

            if (mode == "oobe") {
                run_firstboot_if_real ();
            } else if (install_apply_real ()) {
                run_install_real ();
            } else {
                simulate_progress ();
            }
        }

        private void simulate_progress () {
            int done_idx = seq.length - 1;
            tick_id = Timeout.add (50, () => {
                progress += 0.0035;
                if (progress >= 1.0) {
                    progress = 1.0;
                    ring.fraction = 1.0;
                    ring.label = "100%";
                    set_stage (1.0);
                    tick_id = 0;
                    Timeout.add (800, () => { go_to (done_idx); return false; });
                    return false;
                }
                ring.fraction = progress;
                ring.label = "%d%%".printf ((int) (progress * 100));
                set_stage (progress);
                return true;
            });
        }

        private void run_install_real () {
            if (sel_disk < 0) { install_status.label = "No disk selected"; return; }
            install_status.label = make_key ? "Creating your Sinty Key" : "Installing " + os_name ();
            progress = 0.05;
            ring.fraction = progress;
            tick_id = Timeout.add (120, () => {
                if (progress < 0.9) {
                    progress += 0.01;
                    ring.fraction = progress;
                    ring.label = "%d%%".printf ((int) (progress * 100));
                }
                return true;
            });
            try {
                var proc = new Subprocess (
                    SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE,
                    "atom-install", make_key ? "--key" : disk_dev[sel_disk], make_key ? disk_dev[sel_disk] : null, null);
                var reader = new DataInputStream (proc.get_stdout_pipe ());
                var detail = new StringBuilder ();
                read_install_output (proc, reader, detail);
            } catch (Error e) {
                if (tick_id != 0) { Source.remove (tick_id); tick_id = 0; }
                stop_timers ();
                install_status.label = "Installation failed";
                install_hint.label = e.message;
                warning ("atom-install: %s", e.message);
            }
        }

        private void read_install_output (Subprocess proc, DataInputStream reader, StringBuilder detail) {
            reader.read_line_utf8_async.begin (Priority.DEFAULT, null, (o, r) => {
                string? line = null;
                try {
                    line = reader.read_line_utf8_async.end (r);
                } catch (Error e) {
                    detail.append (e.message);
                }
                if (line != null) {
                    install_output_line (line.strip (), detail);
                    read_install_output (proc, reader, detail);
                    return;
                }
                proc.wait_async.begin (null, (wo, wr) => {
                    bool ok = false;
                    try {
                        proc.wait_async.end (wr);
                        ok = proc.get_successful ();
                    } catch (Error e) {
                        detail.append (e.message);
                    }
                    install_finished (ok, detail.str.strip ());
                });
            });
        }

        private void install_output_line (string line, StringBuilder detail) {
            if (line.has_prefix ("progress ")) {
                int percent = int.parse (line.substring (9));
                if (tick_id != 0) { Source.remove (tick_id); tick_id = 0; }
                progress = 0.05 + 0.9 * (percent.clamp (0, 100) / 100.0);
                ring.fraction = progress;
                ring.label = "%d%%".printf ((int) (progress * 100));
                return;
            }
            if (line == "") return;
            if (detail.len > 0) detail.append_c ('\n');
            detail.append (line);
        }

        private void install_finished (bool ok, string detail) {
            if (tick_id != 0) { Source.remove (tick_id); tick_id = 0; }
            if (ok) {
                ring.fraction = 1.0;
                ring.label = "100%";
                install_status.label = "Finishing up";
                Timeout.add (700, () => { go_to (seq.length - 1); return false; });
                return;
            }
            stop_timers ();
            install_status.label = "Installation failed";
            if (detail != "") {
                install_hint.label = detail;
                warning ("atom-install failed: %s", detail);
            }
        }

        private void set_stage (double p) {
            string s;
            if (mode == "oobe") {
                if (p < 0.30)      s = "Creating your account";
                else if (p < 0.65) s = "Applying region and keyboard";
                else if (p < 0.90) s = "Configuring the session";
                else               s = "Finishing up";
            } else {
                if (p < 0.12)      s = "Preparing the disk";
                else if (p < 0.30) s = "Creating partitions";
                else if (p < 0.62) s = "Copying system files";
                else if (p < 0.80) s = "Installing the bootloader";
                else if (p < 0.94) s = "Applying your settings";
                else               s = "Finishing up";
            }
            if (install_status.label != s) install_status.label = s;
        }

        private void stop_timers () {
            if (tick_id != 0) { Source.remove (tick_id); tick_id = 0; }
            if (hint_id != 0) { Source.remove (hint_id); hint_id = 0; }
        }
    }
}
