from deluge.plugins.init import PluginInitBase


# Deluge's plugin manager starts a plugin enabled at runtime through
# instance.plugin, so the entry point is the PluginInitBase wrapper, not the
# core class itself.
class CorePlugin(PluginInitBase):
    def __init__(self, plugin_name):
        from .core import CorePlugin as _plugin_cls

        self._plugin_cls = _plugin_cls
        super().__init__(plugin_name)


__all__ = ['CorePlugin']
