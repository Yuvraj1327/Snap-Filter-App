"""Parameter tables for the 100 hairstyles and 50 beards of the New Looks catalogue (pure data, no Blender import).

The 10 original models (classic_short, textured_crop, side_part, modern_quiff, curly_top, light_stubble, short_boxed_beard,
full_beard, goatee, mustache) are produced by `generate_filters.py` and are NEVER regenerated here. The remaining 90 hairstyles and
45 beards are produced by `generate_catalog.py` from the tables below. Every entry differs from the others in GEOMETRY (length
profile, fade, volume, comb direction, curl, parting, fringe, gathered shapes, rope/row styles, or beard zone shape, length,
strand mode) and not merely in colour. Colour is a separate, secondary parameter.

Hair parameters (all lengths in metres, on the generator's 15.6 cm reference head):
  top / side / back   strand length on the crown / above the ears / at the nape
  front               length at the hairline (None = same as top)
  fade                (length at the bottom, z where the fade starts, z where it reaches full length) or None
  comb                direction of top strands (x = right, y = -forward / +back, z = up)
  front_comb          optional direction for the front third
  part                x of a parting line (None = no parting); part_dir the sideways comb either side of it
  lift_top / lift_side how far strands stand off the scalp (0 = lie flat, 1 = straight out)
  grav / back_sweep   how much strands fall / sweep backwards
  curl                (turns, radius) of the helix; (0, 0) = straight
  cut                 z below which the fringe is cut off (None = natural)
  n_roots             strand count (density)
  width               hair-card width
  mode                normal | mohawk | rows | gather | ropes | afro
  accept_x            half width of the strip for the mohawk mode
  tie / hang / bun    gathered styles: tie point (m), hanging length, bun radius (0 = ponytail)
  hair_raise          raises the hairline (bald temples / receding)
  jitter              random wobble of the strand direction
"""

from __future__ import annotations

HAIR_COLOURS = {
    "brown": (0.16, 0.085, 0.045), "black": (0.045, 0.04, 0.04), "chestnut": (0.26, 0.12, 0.05),
    "dark_brown": (0.09, 0.05, 0.03), "blond": (0.62, 0.46, 0.20), "dirty_blond": (0.40, 0.29, 0.13),
    "auburn": (0.28, 0.08, 0.035), "ginger": (0.45, 0.16, 0.04), "grey": (0.42, 0.42, 0.43),
    "salt_pepper": (0.28, 0.27, 0.27), "white": (0.72, 0.72, 0.70), "blue_black": (0.025, 0.03, 0.05),
}

UP = (0.0, 0.0, 1.0)
BACK = (0.0, 1.0, 0.2)
FWD = (0.0, -1.0, -0.15)
DOWN = (0.0, 0.0, -1.0)

HAIR_DEFAULT = dict(
    top=0.02, side=0.012, back=0.012, front=None, fade=None, comb=DOWN, front_comb=None, part=None, part_dir=1.0,
    lift_top=0.22, lift_side=0.08, grav=0.5, back_sweep=0.0, curl=(0, 0), cut=None, n_roots=1100, width=0.0098,
    mode="normal", accept_x=0.0, tie=None, hang=0.0, bun=0.0, hair_raise=0.0, jitter=0.035, color="brown", hl=0.3,
    spacing=0.0, rope_len=0.0,
)


def H(id_, name, **p):
    return (id_, name, {**HAIR_DEFAULT, **p})


# Re-tuned copies of generated styles whose first version did not look like their name (checked against the 2D design and a render).
# Built by `generate_catalog.py --improved-hair` into lens_studio/improved/; the first versions in lens_studio/assets stay untouched.
IMPROVED_HAIR = {
    # first version: a dishevelled curly quiff (curl amplitude 0.7 cm on a 6.5 cm style). The 2D design is a smooth, ear-to-jaw wave.
    "wavy_medium": dict(top=0.070, side=0.072, back=0.078, comb=(0.3, -0.2, 0.1), lift_top=0.18, lift_side=0.03, grav=0.75, curl=(0.9, 0.0035), n_roots=1800, jitter=0.02, color="chestnut"),
}

# (id, display name, parameters) for the 90 NEW hairstyles. The five original hairstyles are listed in ORIGINAL_HAIR.
NEW_HAIR = [
    # ---- very short / military -------------------------------------------------------------------------------
    H("buzz_cut", "Buzz Cut", top=0.004, side=0.004, back=0.004, n_roots=700, lift_top=0.05, color="black"),
    H("crew_cut", "Crew Cut", top=0.022, side=0.006, back=0.006, fade=(0.003, 0.0, 0.05), comb=FWD, lift_top=0.35, color="dark_brown"),
    H("high_and_tight", "High and Tight", top=0.014, side=0.002, back=0.002, fade=(0.0015, 0.045, 0.085), lift_top=0.4, n_roots=800, color="black"),
    H("butch_cut", "Butch Cut", top=0.010, side=0.010, back=0.010, lift_top=0.12, n_roots=900, color="brown"),
    H("brush_cut", "Brush Cut", top=0.030, side=0.007, back=0.006, fade=(0.003, 0.0, 0.055), comb=UP, lift_top=0.95, n_roots=1100, color="dark_brown"),
    H("flat_top", "Flat Top", top=0.032, side=0.004, back=0.004, fade=(0.002, 0.02, 0.07), comb=UP, lift_top=1.0, grav=0.05, n_roots=1100, color="black"),
    H("ivy_league", "Ivy League", top=0.034, side=0.012, back=0.010, front=0.040, comb=(0.5, -0.4, 0.0), part=-0.025, part_dir=0.6, lift_top=0.28, color="chestnut"),
    H("french_crop", "French Crop", top=0.018, side=0.005, back=0.005, fade=(0.003, 0.0, 0.05), front=0.024, comb=FWD, cut=0.058, lift_top=0.2, color="brown"),
    H("caesar_cut", "Caesar Cut", top=0.016, side=0.009, back=0.009, front=0.021, comb=FWD, cut=0.052, lift_top=0.12, n_roots=1000, color="dark_brown"),
    # ---- fades ----------------------------------------------------------------------------------------------
    H("low_fade", "Low Fade", top=0.034, side=0.012, back=0.012, fade=(0.002, -0.005, 0.040), comb=(0.3, -0.5, 0.1), lift_top=0.35, color="black"),
    H("mid_fade", "Mid Fade", top=0.036, side=0.012, back=0.012, fade=(0.002, 0.012, 0.062), comb=(0.2, -0.5, 0.2), lift_top=0.4, color="black"),
    H("high_fade", "High Fade", top=0.040, side=0.012, back=0.012, fade=(0.0015, 0.032, 0.080), comb=UP, lift_top=0.55, color="dark_brown"),
    H("drop_fade", "Drop Fade", top=0.036, side=0.012, back=0.014, fade=(0.002, 0.0, 0.06), comb=(0.1, -0.4, 0.2), lift_top=0.4, back_sweep=0.5, color="black"),
    H("taper_fade", "Taper Fade", top=0.030, side=0.010, back=0.010, fade=(0.004, -0.01, 0.045), comb=(0.4, -0.4, 0.0), lift_top=0.3, color="brown"),
    H("skin_fade", "Skin Fade", top=0.038, side=0.0, back=0.0, fade=(0.0008, 0.02, 0.075), comb=(0.2, -0.4, 0.3), lift_top=0.5, n_roots=1000, color="black"),
    H("burst_fade", "Burst Fade", top=0.040, side=0.010, back=0.020, fade=(0.002, 0.0, 0.05), comb=UP, lift_top=0.6, back_sweep=0.2, color="dark_brown"),
    H("fade_comb_over", "Fade with Comb Over", top=0.040, side=0.010, back=0.010, fade=(0.002, 0.01, 0.06), comb=(1.0, -0.2, -0.1), part=-0.04, part_dir=1.0, lift_top=0.25, color="chestnut"),
    # ---- pompadour / quiff / spike --------------------------------------------------------------------------
    H("pompadour", "Pompadour", top=0.034, side=0.010, back=0.014, front=0.075, fade=(0.004, 0.0, 0.05), comb=BACK, front_comb=(0.0, 0.5, 1.0), lift_top=0.7, grav=0.18, back_sweep=0.9, n_roots=1500, color="black", hl=0.5),
    H("short_pompadour", "Short Pompadour", top=0.026, side=0.008, back=0.010, front=0.052, fade=(0.003, 0.0, 0.05), comb=BACK, front_comb=(0.0, 0.4, 1.0), lift_top=0.6, grav=0.22, back_sweep=0.7, color="dark_brown"),
    H("volume_pompadour", "Volume Pompadour", top=0.040, side=0.014, back=0.018, front=0.095, comb=BACK, front_comb=(0.0, 0.6, 1.0), lift_top=0.85, grav=0.12, back_sweep=1.1, n_roots=1700, color="black", hl=0.55),
    H("classic_quiff", "Classic Quiff", top=0.030, side=0.012, back=0.012, front=0.060, comb=BACK, front_comb=(0.0, -0.4, 1.0), lift_top=0.55, back_sweep=0.7, n_roots=1400, color="chestnut"),
    H("textured_quiff", "Textured Quiff", top=0.034, side=0.010, back=0.010, front=0.056, fade=(0.003, 0.0, 0.05), comb=(0.0, -0.3, 1.0), lift_top=0.6, jitter=0.09, back_sweep=0.5, n_roots=1500, color="brown"),
    H("messy_quiff", "Messy Quiff", top=0.036, side=0.012, back=0.012, front=0.058, comb=(0.3, -0.2, 1.0), lift_top=0.6, jitter=0.16, back_sweep=0.5, n_roots=1400, color="dirty_blond"),
    H("faux_hawk", "Faux Hawk", top=0.040, side=0.008, back=0.010, front=0.055, fade=(0.003, 0.02, 0.07), comb=(0.0, 0.1, 1.0), lift_top=0.8, grav=0.15, n_roots=1300, color="black"),
    H("mohawk", "Mohawk", top=0.055, side=0.0, back=0.050, mode="mohawk", accept_x=0.013, comb=UP, lift_top=0.95, grav=0.1, n_roots=700, width=0.011, color="black"),
    H("spiky_short", "Short Spikes", top=0.032, side=0.008, back=0.012, comb=UP, lift_top=1.0, grav=0.04, jitter=0.12, n_roots=1100, color="blond"),
    H("spiky_long", "Long Spikes", top=0.060, side=0.010, back=0.020, comb=UP, lift_top=1.0, grav=0.06, jitter=0.15, n_roots=1100, width=0.0125, color="black"),
    H("anime_spikes", "Swept Spikes", top=0.052, side=0.014, back=0.016, front=0.062, comb=(0.5, 0.2, 1.0), lift_top=0.95, grav=0.08, jitter=0.1, n_roots=1100, width=0.012, color="blue_black"),
    # ---- slick back / undercut -----------------------------------------------------------------------------
    H("slick_back", "Slick Back", top=0.042, side=0.018, back=0.024, comb=(0.0, 1.0, 0.1), lift_top=0.12, lift_side=0.05, grav=0.4, back_sweep=0.8, n_roots=1500, color="black", hl=0.6),
    H("slick_back_fade", "Slick Back with Fade", top=0.046, side=0.010, back=0.014, fade=(0.002, 0.0, 0.055), comb=(0.0, 1.0, 0.15), lift_top=0.15, back_sweep=0.8, n_roots=1400, color="dark_brown", hl=0.6),
    H("wet_look_slick", "Wet Look Slick", top=0.040, side=0.016, back=0.022, comb=(0.0, 1.0, 0.0), lift_top=0.04, lift_side=0.02, grav=0.5, back_sweep=0.8, n_roots=1600, color="blue_black", hl=0.9),
    H("undercut", "Undercut", top=0.050, side=0.003, back=0.003, fade=(0.0025, 0.04, 0.06), comb=(0.0, 1.0, 0.2), lift_top=0.3, back_sweep=0.7, n_roots=1400, color="brown"),
    H("undercut_side_part", "Undercut Side Part", top=0.048, side=0.003, back=0.003, fade=(0.0025, 0.04, 0.06), comb=(-1.0, -0.15, 0.1), part=0.03, part_dir=1.0, lift_top=0.3, n_roots=1400, color="chestnut"),
    H("undercut_quiff", "Undercut Quiff", top=0.046, side=0.003, back=0.003, front=0.068, fade=(0.0025, 0.04, 0.06), comb=BACK, front_comb=(0.0, 0.2, 1.0), lift_top=0.6, back_sweep=0.8, n_roots=1400, color="black"),
    H("undercut_fringe", "Undercut with Fringe", top=0.044, side=0.003, back=0.003, fade=(0.0025, 0.04, 0.06), comb=FWD, cut=0.046, lift_top=0.22, n_roots=1400, color="dark_brown"),
    H("disconnected_undercut", "Disconnected Undercut", top=0.070, side=0.002, back=0.002, fade=(0.0015, 0.055, 0.065), comb=(0.2, 0.9, 0.3), lift_top=0.4, back_sweep=0.6, n_roots=1500, color="black"),
    # ---- parts / comb over ------------------------------------------------------------------------------------
    H("deep_side_part", "Deep Side Part", top=0.040, side=0.011, back=0.011, comb=(-1.0, -0.25, -0.1), part=0.046, part_dir=1.0, lift_top=0.28, color="brown"),
    H("hard_part", "Hard Part", top=0.034, side=0.006, back=0.006, fade=(0.003, 0.0, 0.05), comb=(-1.0, -0.2, -0.1), part=0.030, part_dir=1.0, lift_top=0.2, jitter=0.01, color="dark_brown"),
    H("comb_over", "Comb Over", top=0.048, side=0.009, back=0.009, comb=(1.0, -0.1, -0.2), part=-0.050, part_dir=1.0, lift_top=0.18, color="salt_pepper"),
    H("middle_part", "Middle Part", top=0.052, side=0.030, back=0.025, comb=(1.0, -0.1, -0.1), part=0.0, part_dir=1.0, lift_top=0.25, lift_side=0.12, color="dirty_blond"),
    H("curtains", "Curtains", top=0.056, side=0.050, back=0.030, comb=(1.0, -0.1, -0.2), part=0.0, part_dir=1.0, lift_top=0.2, lift_side=0.15, grav=0.7, n_roots=1400, color="brown"),
    H("receding_short", "Short with Receding Hairline", top=0.016, side=0.008, back=0.008, hair_raise=0.020, lift_top=0.1, n_roots=800, color="salt_pepper"),
    H("thin_top_crop", "Thinning Crop", top=0.012, side=0.007, back=0.007, hair_raise=0.012, lift_top=0.08, n_roots=650, color="grey"),
    # ---- fringes / bangs -------------------------------------------------------------------------------------
    H("textured_fringe", "Textured Fringe", top=0.030, side=0.008, back=0.010, front=0.036, fade=(0.003, 0.0, 0.05), comb=FWD, cut=0.050, lift_top=0.3, jitter=0.1, n_roots=1400, color="dark_brown"),
    H("straight_fringe", "Straight Fringe", top=0.030, side=0.012, back=0.012, front=0.038, comb=FWD, cut=0.048, lift_top=0.08, jitter=0.012, n_roots=1400, color="black"),
    H("side_swept_fringe", "Side Swept Fringe", top=0.040, side=0.014, back=0.014, front=0.050, comb=(0.9, -0.7, -0.1), cut=0.045, lift_top=0.15, n_roots=1400, color="chestnut"),
    H("messy_fringe", "Messy Fringe", top=0.036, side=0.014, back=0.014, front=0.044, comb=(0.2, -0.9, 0.1), cut=0.046, jitter=0.16, lift_top=0.3, n_roots=1400, color="dirty_blond"),
    H("long_fringe", "Long Fringe", top=0.050, side=0.022, back=0.022, front=0.066, comb=(0.5, -0.8, -0.2), cut=0.030, lift_top=0.1, grav=0.8, n_roots=1500, color="blue_black"),
    H("bowl_cut", "Bowl Cut", top=0.030, side=0.030, back=0.026, front=0.034, comb=FWD, cut=0.046, lift_top=0.05, lift_side=0.05, grav=0.8, n_roots=1500, color="black"),
    H("mushroom_cut", "Mushroom Cut", top=0.040, side=0.016, back=0.016, front=0.050, comb=FWD, cut=0.040, lift_top=0.32, lift_side=0.1, grav=0.7, n_roots=1500, color="brown"),
    # ---- curly / afro ------------------------------------------------------------------------------------------
    H("curly_fade", "Curly Fade", top=0.052, side=0.004, back=0.004, fade=(0.002, 0.02, 0.07), comb=(0, -0.3, 0.3), lift_top=0.7, curl=(1.8, 0.010), n_roots=1000, width=0.014, color="black"),
    H("curly_medium", "Medium Curls", top=0.060, side=0.028, back=0.028, comb=(0, -0.2, 0.2), lift_top=0.55, lift_side=0.3, curl=(2.0, 0.012), n_roots=1050, width=0.015, color="dark_brown"),
    H("curly_long", "Long Curls", top=0.090, side=0.075, back=0.090, comb=DOWN, lift_top=0.5, lift_side=0.3, grav=0.7, curl=(3.0, 0.013), n_roots=1000, width=0.016, color="auburn"),
    H("curly_fringe", "Curly Fringe", top=0.044, side=0.010, back=0.012, front=0.052, fade=(0.003, 0.0, 0.05), comb=FWD, cut=0.048, lift_top=0.5, curl=(1.6, 0.010), n_roots=1000, width=0.014, color="black"),
    H("short_afro", "Short Afro", top=0.045, side=0.040, back=0.040, mode="afro", curl=(3.5, 0.008), lift_top=1.0, lift_side=1.0, grav=0.02, n_roots=1700, width=0.014, color="black"),
    H("afro", "Afro", top=0.085, side=0.080, back=0.080, mode="afro", curl=(4.0, 0.010), lift_top=1.0, lift_side=1.0, grav=0.02, n_roots=1900, width=0.016, color="black"),
    H("twist_sponge", "Sponge Twists", top=0.028, side=0.005, back=0.005, fade=(0.003, 0.0, 0.05), comb=UP, lift_top=1.0, curl=(4.5, 0.004), n_roots=1300, width=0.010, color="black"),
    H("coily_crop", "Coily Crop", top=0.025, side=0.008, back=0.008, fade=(0.003, 0.02, 0.06), comb=UP, lift_top=0.9, curl=(3.5, 0.005), n_roots=1300, width=0.010, color="blue_black"),
    H("ringlets", "Ringlets", top=0.100, side=0.090, back=0.100, comb=DOWN, lift_top=0.4, lift_side=0.3, grav=0.75, curl=(4.0, 0.010), n_roots=1000, width=0.015, color="ginger"),
    # ---- wavy -------------------------------------------------------------------------------------------------
    H("wavy_medium", "Wavy Medium", top=0.065, side=0.040, back=0.042, comb=(0.3, -0.2, 0.1), lift_top=0.35, lift_side=0.15, grav=0.6, curl=(1.1, 0.007), n_roots=1400, color="chestnut"),
    H("wavy_short", "Short Waves", top=0.040, side=0.014, back=0.014, fade=(0.004, 0.0, 0.05), comb=(0.2, -0.4, 0.2), lift_top=0.4, curl=(1.0, 0.005), n_roots=1300, color="dark_brown"),
    H("wavy_long", "Long Waves", top=0.110, side=0.110, back=0.120, comb=DOWN, lift_top=0.25, lift_side=0.12, grav=0.8, curl=(1.6, 0.009), n_roots=1400, color="dirty_blond"),
    H("surfer_hair", "Surfer Hair", top=0.070, side=0.060, back=0.062, front=0.078, comb=(0.3, -0.3, -0.05), lift_top=0.3, grav=0.7, curl=(1.2, 0.008), jitter=0.07, n_roots=1400, color="blond"),
    H("beach_waves", "Beach Waves", top=0.085, side=0.085, back=0.090, comb=DOWN, lift_top=0.3, lift_side=0.2, grav=0.75, curl=(1.4, 0.010), jitter=0.06, n_roots=1400, color="dirty_blond"),
    H("wavy_slick", "Wavy Slick Back", top=0.062, side=0.030, back=0.040, comb=(0.0, 1.0, 0.1), lift_top=0.15, grav=0.5, back_sweep=0.7, curl=(1.0, 0.006), n_roots=1400, color="black", hl=0.6),
    # ---- long / medium straight --------------------------------------------------------------------------------
    H("long_layered", "Long Layered", top=0.100, side=0.150, back=0.180, comb=(0.6, -0.1, -0.2), part=0.0, part_dir=1.0, lift_top=0.25, lift_side=0.1, grav=0.9, n_roots=1700, color="brown"),
    H("long_straight", "Long Straight", top=0.120, side=0.170, back=0.200, comb=DOWN, lift_top=0.15, lift_side=0.05, grav=1.0, n_roots=1700, jitter=0.012, color="black", hl=0.55),
    H("shoulder_length", "Shoulder Length", top=0.090, side=0.110, back=0.115, comb=(0.6, -0.1, -0.2), part=0.0, lift_top=0.2, lift_side=0.08, grav=0.9, n_roots=1600, color="chestnut"),
    H("rocker_hair", "Rocker", top=0.095, side=0.120, back=0.130, comb=(0.2, 0.5, 0.0), lift_top=0.3, grav=0.8, jitter=0.1, n_roots=1600, color="dark_brown"),
    H("viking_swept", "Swept Back Long", top=0.110, side=0.090, back=0.150, fade=(0.004, 0.0, 0.04), comb=(0.0, 1.0, 0.0), lift_top=0.15, grav=0.8, back_sweep=0.9, n_roots=1600, color="dirty_blond"),
    H("long_slick_back", "Long Slick Back", top=0.100, side=0.080, back=0.140, comb=(0.0, 1.0, 0.0), lift_top=0.08, lift_side=0.03, grav=0.8, back_sweep=1.0, n_roots=1600, color="black", hl=0.7),
    H("mullet", "Mullet", top=0.040, side=0.014, back=0.140, comb=(0.2, -0.3, 0.2), lift_top=0.45, lift_side=0.05, grav=0.9, jitter=0.07, n_roots=1500, color="chestnut"),
    H("shag", "Shag", top=0.065, side=0.075, back=0.090, comb=(0.5, -0.5, 0.0), lift_top=0.45, lift_side=0.25, grav=0.7, jitter=0.11, n_roots=1600, color="auburn"),
    H("hippie_long", "Hippie Long Hair", top=0.130, side=0.170, back=0.190, comb=(0.4, 0.0, -0.1), part=0.0, lift_top=0.2, grav=0.9, jitter=0.1, curl=(0.9, 0.006), n_roots=1700, color="dirty_blond"),
    H("long_curly_layered", "Long Curly Layered", top=0.110, side=0.120, back=0.150, comb=DOWN, lift_top=0.5, lift_side=0.3, grav=0.7, curl=(3.0, 0.012), n_roots=1050, width=0.016, color="brown"),
    # ---- bobs / pixie (unisex) -------------------------------------------------------------------------------------
    H("pixie_cut", "Pixie Cut", top=0.034, side=0.012, back=0.010, front=0.042, comb=(0.5, -0.6, 0.0), cut=0.046, lift_top=0.35, jitter=0.07, n_roots=1200, color="blond"),
    H("bob_cut", "Bob Cut", top=0.060, side=0.060, back=0.050, comb=(0.7, -0.1, -0.2), part=0.0, lift_top=0.1, lift_side=0.02, grav=1.0, n_roots=1600, jitter=0.012, color="black", hl=0.6),
    H("lob", "Long Bob", top=0.070, side=0.100, back=0.090, comb=(0.6, -0.1, -0.2), part=0.02, lift_top=0.12, lift_side=0.03, grav=1.0, n_roots=1600, color="chestnut"),
    H("layered_bob", "Layered Bob", top=0.070, side=0.070, back=0.060, comb=(0.6, -0.2, -0.1), part=0.0, lift_top=0.3, lift_side=0.1, grav=0.9, jitter=0.07, n_roots=1600, color="auburn"),
    H("bangs_bob", "Bob with Bangs", top=0.062, side=0.060, back=0.052, front=0.050, comb=FWD, cut=0.040, lift_top=0.1, grav=1.0, n_roots=1600, jitter=0.012, color="black", hl=0.6),
    # ---- gathered -------------------------------------------------------------------------------------------------
    H("man_bun", "Man Bun", mode="gather", tie=(0.0, 0.055, 0.105), hang=0.0, bun=0.026, n_roots=900, top=0.1, side=0.1, back=0.1, color="brown"),
    H("top_knot", "Top Knot", mode="gather", tie=(0.0, 0.010, 0.140), hang=0.0, bun=0.024, fade=(0.003, 0.0, 0.05), n_roots=800, top=0.1, side=0.003, back=0.003, color="black"),
    H("ponytail", "Ponytail", mode="gather", tie=(0.0, 0.085, 0.060), hang=0.17, n_roots=900, top=0.1, side=0.1, back=0.1, color="chestnut"),
    H("low_ponytail", "Low Ponytail", mode="gather", tie=(0.0, 0.095, -0.020), hang=0.19, n_roots=900, top=0.1, side=0.1, back=0.1, color="dark_brown"),
    H("half_up_bun", "Half-Up Bun", mode="gather", tie=(0.0, 0.040, 0.118), hang=0.0, bun=0.022, n_roots=800, top=0.1, side=0.05, back=0.06, color="dirty_blond"),
    # ---- ropes / rows -------------------------------------------------------------------------------------------------
    H("cornrows", "Cornrows", mode="rows", spacing=0.016, top=0.12, side=0.07, back=0.08, comb=(0.0, 1.0, 0.0), lift_top=0.02, lift_side=0.02, grav=0.05, n_roots=520, width=0.008, color="black"),
    H("braided_cornrows", "Cornrows into Braids", mode="rows", spacing=0.018, top=0.20, side=0.10, back=0.20, comb=(0.0, 1.0, 0.0), lift_top=0.02, lift_side=0.02, grav=0.6, n_roots=460, width=0.009, color="blue_black"),
    H("short_dreads", "Short Dreadlocks", mode="ropes", rope_len=0.08, top=0.08, side=0.05, back=0.07, lift_top=0.7, lift_side=0.4, grav=0.55, n_roots=240, width=0.013, curl=(5.0, 0.0035), color="dark_brown"),
    H("long_dreads", "Long Dreadlocks", mode="ropes", rope_len=0.26, top=0.2, side=0.22, back=0.26, lift_top=0.5, lift_side=0.2, grav=0.9, n_roots=220, width=0.014, curl=(9.0, 0.0035), color="black"),
    H("box_braids", "Box Braids", mode="ropes", rope_len=0.28, top=0.2, side=0.22, back=0.28, lift_top=0.35, lift_side=0.12, grav=1.0, n_roots=240, width=0.011, curl=(0, 0), jitter=0.01, color="blue_black"),
    H("twists_medium", "Medium Twists", mode="ropes", rope_len=0.10, top=0.1, side=0.07, back=0.09, lift_top=0.8, lift_side=0.5, grav=0.45, n_roots=260, width=0.012, curl=(7.0, 0.004), color="black"),
    H("freeform_locs", "Freeform Locs", mode="ropes", rope_len=0.16, top=0.14, side=0.14, back=0.16, lift_top=0.6, lift_side=0.3, grav=0.75, n_roots=200, width=0.016, curl=(2.5, 0.006), jitter=0.12, color="ginger"),
    H("short_salt_pepper", "Short Salt and Pepper", top=0.022, side=0.008, back=0.008, fade=(0.003, 0.0, 0.05), comb=(0.4, -0.5, 0.0), lift_top=0.25, color="salt_pepper"),
    H("blond_swept_back", "Blond Swept Back", top=0.048, side=0.014, back=0.020, comb=(0.0, 1.0, 0.1), lift_top=0.2, back_sweep=0.8, n_roots=1400, color="blond"),
    H("messy_medium", "Messy Medium", top=0.062, side=0.030, back=0.034, comb=(0.2, -0.2, 0.3), lift_top=0.5, lift_side=0.2, jitter=0.18, n_roots=1400, color="dark_brown"),
]

# The five original hair models (not regenerated) and the five original beards.
ORIGINAL_HAIR = [
    ("classic_short", "Classic Short"), ("textured_crop", "Textured Crop"), ("side_part", "Side Part"),
    ("modern_quiff", "Modern Quiff"), ("curly_top", "Curly Top"),
]
ORIGINAL_BEARD = [
    ("light_stubble", "Light Stubble"), ("short_boxed_beard", "Short Boxed Beard"), ("full_beard", "Full Beard"),
    ("goatee", "Goatee"), ("mustache", "Mustache"),
]

# (id, display name) of the 45 NEW beards; their geometry parameters live in generate_catalog.py (they need numpy).
NEW_BEARD_NAMES = [
    ("designer_stubble", "Designer Stubble"), ("heavy_stubble", "Heavy Stubble"), ("five_oclock_shadow", "Five O'Clock Shadow"),
    ("patchy_stubble", "Patchy Stubble"), ("stubble_goatee", "Stubble Goatee"), ("corporate_beard", "Corporate Beard"),
    ("trimmed_beard", "Trimmed Beard"), ("scruff_beard", "Scruff"), ("tapered_beard", "Tapered Beard"),
    ("ducktail_beard", "Ducktail Beard"), ("rounded_beard", "Rounded Beard"), ("square_beard", "Square Beard"),
    ("garibaldi_beard", "Garibaldi"), ("long_full_beard", "Long Full Beard"), ("viking_beard", "Viking Beard"),
    ("wizard_beard", "Wizard Beard"), ("verdi_beard", "Verdi"), ("lumberjack_beard", "Lumberjack Beard"),
    ("van_dyke", "Van Dyke"), ("extended_goatee", "Extended Goatee"), ("circle_beard", "Circle Beard"),
    ("balbo", "Balbo"), ("anchor_beard", "Anchor Beard"), ("soul_patch", "Soul Patch"),
    ("chin_puff", "Chin Puff"), ("chin_strap", "Chin Strap"), ("chin_curtain", "Chin Curtain"),
    ("pointed_goatee", "Pointed Goatee"), ("imperial_beard", "Imperial"), ("spade_beard", "Spade Beard"),
    ("handlebar_mustache", "Handlebar Mustache"), ("walrus_mustache", "Walrus Mustache"), ("pencil_mustache", "Pencil Mustache"),
    ("fu_manchu", "Fu Manchu"), ("horseshoe_mustache", "Horseshoe Mustache"), ("chevron_mustache", "Chevron Mustache"),
    ("english_mustache", "English Mustache"), ("toothbrush_mustache", "Toothbrush Mustache"), ("dali_mustache", "Dali Mustache"),
    ("zappa_style", "Mustache and Soul Patch"), ("mutton_chops", "Mutton Chops"), ("friendly_mutton_chops", "Friendly Mutton Chops"),
    ("sideburns", "Long Sideburns"), ("old_dutch", "Old Dutch"), ("hulihee", "Hulihee"),
]
