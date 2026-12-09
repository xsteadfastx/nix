--!strict
-- Bar entry: a monochrome glyph that opens the album panel, painted in the bar's
-- own icon colour like the other plugin widgets. The click is bound in
-- plugin.toml under [widget.actions] (`left = "panel-toggle ..."`), so this
-- script only paints -- no onClick handler to keep in sync with the action.
--
-- Not the Navidrome logo: an image cannot take the bar's icon colour, and the
-- 5.6.0 glyph table does not line up with its font, so `disc` is the closest
-- simple mark that actually renders as intended.

barWidget.setGlyph("disc")
barWidget.setTooltip("Navidrome")
