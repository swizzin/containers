from setuptools import setup

setup(
    name='SessionSettings',
    version='1.0',
    packages=['deluge_session_settings'],
    entry_points={
        'deluge.plugin.core': [
            'SessionSettings = deluge_session_settings:CorePlugin',
        ],
    },
    zip_safe=True,
)
