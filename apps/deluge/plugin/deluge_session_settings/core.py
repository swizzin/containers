"""Apply libtorrent session settings from /config/session-settings.json."""

import json
import logging
import os

from deluge import component
from deluge.configmanager import get_config_dir
from deluge.core.rpcserver import export
from deluge.plugins.pluginbase import CorePluginBase

log = logging.getLogger(__name__)

SETTINGS_FILE = 'session-settings.json'


class CorePlugin(CorePluginBase):
    def enable(self):
        self.apply_settings()

    def disable(self):
        pass

    def update(self):
        pass

    def apply_settings(self):
        path = os.path.join(get_config_dir(), SETTINGS_FILE)
        try:
            with open(path, encoding='utf8') as file:
                settings = json.load(file)
        except FileNotFoundError:
            return
        except (OSError, ValueError) as error:
            log.warning('Cannot read %s: %s', path, error)
            return
        if not isinstance(settings, dict):
            log.warning('%s is not a JSON object', path)
            return

        core = component.get('Core')
        applied = 0
        for name, value in settings.items():
            # The two libtorrent lines do not share every setting name, so an
            # unknown one is skipped and the rest of the file still applies.
            try:
                core.apply_session_settings({name: value})
            except Exception as error:
                log.warning('Skipping libtorrent setting %s: %s', name, error)
            else:
                applied += 1
        if applied:
            log.info('Applied %d libtorrent setting(s) from %s', applied, path)

    @export
    def get_session_settings(self, names):
        settings = component.get('Core').session.get_settings()
        return {name: settings.get(name) for name in names}

    @export
    def reload(self):
        self.apply_settings()
        return True
