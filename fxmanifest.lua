fx_version 'cerulean'
game 'gta5'
lua54 'yes'
use_experimental_fxv2_oal 'yes'

name 'nexdev_vehkeys'
author 'NEX.dev (donk)'
description 'Vehicle keys with lockpicking and hotwiring minigames.'
version '1.0.0'

shared_script '@ox_lib/init.lua'

ox_lib 'locale'

shared_scripts {
    'config.lua',
    'shared/utils.lua',
    'bridge/framework.lua',
    'bridge/inventory.lua',
}

client_scripts {
    'bridge/client.lua',
    'client/keys.lua',
    'client/nui.lua',
    'client/effects.lua',
    'client/lockpick.lua',
    'client/hotwire.lua',
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'bridge/server.lua',
    'server/logs.lua',
    'server/security.lua',
    'server/keys.lua',
    'server/main.lua',
}

ui_page 'web/dist/index.html'

files {
    'web/dist/index.html',
    'web/dist/assets/*',
    'locales/*.json',
}

escrow_ignore {
    'config.lua',
    'bridge/*.lua',
}

dependencies {
    'ox_lib',
}
