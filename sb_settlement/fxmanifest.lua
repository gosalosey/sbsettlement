fx_version 'cerulean'
game 'rdr3'
rdr3_warning 'I acknowledge that this is a prerelease build of RedM, and I am aware my resources *will* become incompatible once RedM ships.'
lua54 'yes'

name 'sb_settlement'
description 'Settlement Builder: stake a claim with a flag, raise a homestead piece by piece, keep it up, defend it'
version '1.0.0'

shared_scripts { 'config.lua', 'shared/dims.lua', 'shared/rules.lua' }
client_script 'client/main.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', 'server/main.lua' }

ui_page 'html/index.html'
files { 'html/index.html', 'html/style.css', 'html/app.js', 'html/img/*.png' }

dependencies { 'vorp_core', 'vorp_inventory', 'oxmysql', 'sb_settlement_props' }
