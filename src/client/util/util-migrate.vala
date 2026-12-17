/*
 * Copyright © 2016 Software Freedom Conservancy Inc.
 * Copyright © 2020 Michael Gratton <mike@vee.net>
 *
 * This software is licensed under the GNU Lesser General Public License
 * (version 2.1 or later). See the COPYING file in this distribution.
n */

namespace Util.Migrate {
    public const string OLD_APP_ID = "org.yorba.geary";
    private const string MIGRATED_CONFIG_KEY = "migrated-config";

    public static void old_app_config(Settings newSettings, string old_app_id = OLD_APP_ID) {
        SettingsSchemaSource schemaSource = SettingsSchemaSource.get_default();
        if (Config.GSETTINGS_DIR != null) {
            try {
                schemaSource = new SettingsSchemaSource.from_directory(Config.GSETTINGS_DIR, null, false);
            } catch (Error e) {
                // If it didn't work, do nothing (i.e. use the default GSettings dir)
            }
        }
        SettingsSchema oldSettingsSchema = schemaSource.lookup(old_app_id, false);

        if (newSettings.get_boolean(MIGRATED_CONFIG_KEY))
            return;

        if (oldSettingsSchema != null) {
            Settings oldSettings = new Settings.full(oldSettingsSchema, null, null);
            foreach (string key in newSettings.settings_schema.list_keys()) {
                if (oldSettingsSchema.has_key(key)) {
                    newSettings.set_value(key, oldSettings.get_value(key));
                }
            }
        }

        newSettings.set_boolean(MIGRATED_CONFIG_KEY, true);
    }


}
