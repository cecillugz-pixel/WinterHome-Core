-- The guild launcher is independent. Do not replace vanilla Faction windows,
-- remove native buttons, or redirect the original Faction entry.
if isServer() and not isClient() then return end
return require 'MewrenGuild_Client'
