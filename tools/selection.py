import json, os, sys

BASE = os.path.dirname(os.path.abspath(__file__))

# Curated Fortnite emotes appended to the wheel, in order.
# BASE_PICKS = first 100 (already delivered); EXTRA_PICKS = 321 more
# (250 with intro+loop music, 71 iconic loop-only dances) => 421 Fortnite, 550 total.
BASE_PICKS = [
    # --- Fortnite classics & originals ---
    "fn_boogie_down_e3b4833e",   # Boogie Down
    "fn_build_up_d208f760",      # Build Up
    "fn_capoeira_ee8e69db",      # Capoeira
    "fn_smeeze_b890a101",        # Smeeze
    "fn_infinite_dab_4d6b7907",  # Infinite Dab
    "fn_jiggle_jiggle_14f90e31", # Jiggle Jiggle
    "fn_baller_3ed2cdbd",        # Baller
    "fn_hula_2e165939",          # Hula
    "fn_t_pose_bc6b7ae7",        # T-Pose
    "fn_boneless_a61cecff",      # Boneless
    "fn_chicken_89af550f",       # Chicken
    "fn_criss_cross_92edd6f1",   # Criss Cross
    "fn_running_man_0454d611",   # Running Man
    "fn_sprinkler_448de0ea",     # Sprinkler
    "fn_windmill_floss_61e4e37c",# Windmill Floss
    "fn_crazy_feet_da01ac36",    # Crazy Feet
    "fn_deep_dab_643afb7a",      # Deep Dab
    "fn_dabstand_e1843173",      # Dabstand
    "fn_poki_31e41986",          # Poki
    "fn_glitter_b41f0169",       # Glitter
    "fn_bibbidiba_1788ea97",     # BIBBIDIBA
    "fn_mingle_game_dance_61847eef", # Mingle Game Dance
    "fn_wednesday_s_dance_c6d9da1e", # Wednesday's Dance
    "fn_miku_live_b95ff097",     # Miku Live
    "fn_hot_marat_f53d07cb",     # Hot Marat
    "fn_hooray_50d90875",        # Hooray
    "fn_shoryuken_f7ec60cd",     # Shoryuken!
    "fn_ride_the_pony_e4d8e66f", # Ride The Pony
    "fn_monster_mash_bda5dea9",  # Monster Mash
    "fn_all_i_want_for_christmas_is_you_c5e276da", # All I Want For Christmas Is You
    "fn_waterworks_44ea08e5",    # Waterworks
    "fn_pirouette_718b6189",     # Pirouette
    "fn_stargazing_e7bb0cdc",    # Stargazing
    "fn_timeless_520e5901",      # Timeless
    "fn_woke_up_bb70e0bb",       # Woke Up
    "fn_15_minutes_ec86a227",    # 15 MINUTES
    "fn_touch_b41e34fd",         # Touch
    "fn_side_step_b0d7cd52",     # Side Step
    "fn_squeak_step_fae86421",   # Squeak Step
    "fn_dream_feet_36001432",    # Dream Feet
    # --- Hit-song emotes ---
    "fn_apt_60fbedff",           # APT.
    "fn_bad_guy_e5dcd58f",       # bad guy
    "fn_birds_of_a_feather_fc46ca56", # BIRDS OF A FEATHER
    "fn_die_with_a_smile_7fac973d", # Die With A Smile
    "fn_pink_pony_club_44e1f62c", # Pink Pony Club
    "fn_please_please_please_387fb871", # Please Please Please
    "fn_good_luck_babe_b12377d4", # Good Luck, Babe!
    "fn_taste_d6a065f7",         # Taste
    "fn_made_you_look_7940db98", # Made You Look
    "fn_lush_life_04b170de",     # Lush Life
    "fn_new_woman_5d4eef45",     # New Woman
    "fn_like_jennie_ce57aeaf",   # like JENNIE
    "fn_tik_tok_0d37d2a2",       # TiK ToK
    "fn_blinding_lights_8c857da0", # Blinding Lights
    "fn_take_on_me_121fa938",    # Take On Me
    "fn_mr_brightside_195eccae", # Mr. Brightside
    "fn_get_lucky_526aea2b",     # Get Lucky
    "fn_get_schwifty_276061f8",  # Get Schwifty
    "fn_all_about_that_bass_e76b4ecb", # All About That Bass
    "fn_california_love_ec048d3c", # California Love
    "fn_nuthin_but_a_g_thang_d29a3511", # Nuthin But A G Thang
    "fn_ransom_731a9020",        # Ransom
    "fn_mask_off_6c365efb",      # Mask Off
    "fn_humble_0f84b0ca",        # HUMBLE
    "fn_smooth_operator_29ac0cde", # Smooth Operator
    "fn_song_2_8dca4827",        # Song 2
    "fn_somebody_that_i_used_to_know_b2f66e99", # Somebody That I Used To Know
    "fn_wake_me_up_930f4fbc",    # Wake Me Up
    "fn_chandelier_532f1078",    # Chandelier
    "fn_roar_d42b65e3",          # Roar
    "fn_royals_e0d23914",        # Royals
    "fn_woman_4ba627f5",         # Woman
    "fn_just_a_girl_785cff78",   # Just a Girl
    "fn_buddy_holly_d9a33320",   # Buddy Holly
    "fn_black_beatles_c6849cb4", # Black Beatles
    "fn_swag_surfin_62d569da",   # Swag Surfin'
    "fn_sucker_5632d1b3",        # Sucker
    "fn_that_s_so_true_8fea7654",# That's So True
    "fn_latch_ab439234",         # Latch
    "fn_you_should_see_me_in_a_crown_64013fa0", # you should see me in a crown
    # --- Traversal emotes (W: walk while dancing) ---
    "fn_big_dawgs_9d473072",     # Big Dawgs
    "fn_havana_a5475ebe",        # Havana
    "fn_coffin_e54e4587",        # Coffin
    "fn_beggin_e26e4368",        # Beggin'
    "fn_imperial_march_da90adbd",# Imperial March
    "fn_sand_walk_fc7c5278",     # Sand Walk
    "fn_skippin_pretty_a83191be",# Skippin' Pretty
    "fn_stateside_b39b5369",     # Stateside
    "fn_stupid_sexy_skiing_aa8981cb", # Stupid Sexy Skiing
    "fn_surf_s_up_88b3e3aa",     # Surf's Up!
    "fn_xo_tour_llif3_2d2846a7", # XO Tour Llif3
    "fn_agora_hills_b602f322",   # Agora Hills
    "fn_beat_chopper_b52242ab",  # Beat Chopper
    "fn_boomin_71dbe65e",        # Boomin'
    "fn_bouncer_d2b81d5a",       # Bouncer
    "fn_heely_out_b2364a46",     # Heely Out
    "fn_riot_rowdy_pipe_n_8411fb38", # RIOT (Rowdy Pipe'n)
    "fn_sing_along_2ea5760e",    # Sing Along
    "fn_beautiful_things_a07993a4", # Beautiful Things
    "fn_big_wave_05b0e062",      # Big Wave
]

# --- 250 more music emotes (intro + loop) ---
INTRO_PICKS = [
    "fn_100_pure_love_b759b153",  # [ ] 100% Pure Love (16.9s)
    "fn_12_to_12_d4571722",  # [ ] 12 to 12 (8.3s)
    "fn_360_dc0c8b4a",  # [ ] 360 (8.7s)
    "fn_insert_laughter_here_31af6d41",  # [ ] [Insert Laughter Here] (9.1s)
    "fn_a_bar_song_134fd315",  # [ ] A Bar Song (12.2s)
    "fn_a_tear_in_space_airlock_01140b63",  # [ ] A Tear In Space (Airlock) (10.9s)
    "fn_a_meow_zing_beat_a317cab7",  # [ ] A-meow-zing Beat (9.8s)
    "fn_afk_70ffd019",  # [ ] AFK (15.2s)
    "fn_ain_t_it_fun_05e6d3a7",  # [ ] Ain't It Fun (9.8s)
    "fn_all_red_8a9696a2",  # [ ] all red (7.2s)
    "fn_allen_s_snack_f36099fd",  # [ ] Allen's Snack (10.0s)
    "fn_amazing_feets_4355cf39",  # [ ] Amazing Feets (10.7s)
    "fn_ambitious_67e89635",  # [ ] Ambitious (9.8s)
    "fn_and_the_crowd_goes_wild_265b1d67",  # [ ] And The Crowd Goes Wild (10.5s)
    "fn_aperture_d4f9c88f",  # [ ] Aperture (8.0s)
    "fn_applaud_62d1d6c2",  # [ ] Applaud (0.8s)
    "fn_are_you_worthy_2de78c7e",  # [ ] Are you Worthy? (8.4s)
    "fn_ask_me_00e47ead",  # [ ] Ask Me (9.6s)
    "fn_atmosphere_eaa3403c",  # [ ] Atmosphere (15.8s)
    "fn_attraction_b1373f15",  # [ ] Attraction (9.3s)
    "fn_aura_transfer_05261e8b",  # [ ] Aura Transfer (8.8s)
    "fn_baila_94da5e1b",  # [ ] Baila! (7.8s)
    "fn_baile_inolvidable_1c68ebee",  # [ ] BAILE INoLVIDABLE (22.2s)
    "fn_balance_board_2801b077",  # [ ] Balance Board (8.1s)
    "fn_bangaranga_4fed7681",  # [ ] Bangaranga (7.9s)
    "fn_banner_wave_bf1770e3",  # [ ] Banner Wave (8.1s)
    "fn_barbaras_rhabarberbar_8416b548",  # [ ] Barbaras Rhabarberbar (8.9s)
    "fn_barrier_breaker_66c88d29",  # [W] Barrier Breaker (10.7s)
    "fn_bass_flexer_814f34f8",  # [ ] Bass Flexer (3.0s)
    "fn_bat_signal_1c6c0c5b",  # [ ] Bat Signal (5.3s)
    "fn_battle_of_the_bows_1642b153",  # [ ] Battle of the Bows (8.8s)
    "fn_bazooka_562c6a99",  # [ ] Bazooka (12.4s)
    "fn_bb_belt_c8e26db5",  # [ ] bb belt (7.3s)
    "fn_bear_hug_37916336",  # [ ] Bear Hug (3.8s)
    "fn_beast_blastin_4bf75b21",  # [ ] Beast Blastin' (8.3s)
    "fn_bed_chem_e6ed0272",  # [ ] Bed Chem (20.7s)
    "fn_behold_ab063237",  # [ ] Behold! (3.9s)
    "fn_bend_back_067d014b",  # [ ] Bend Back (10.2s)
    "fn_bet_84e53f7a",  # [ ] Bet (8.2s)
    "fn_big_feeling_483bdf36",  # [ ] BIG FEELING (20.5s)
    "fn_bike_to_go_c6bfdbfd",  # [W] Bike to Go (9.1s)
    "fn_billy_s_tricycle_66282530",  # [W] Billy's Tricycle (12.8s)
    "fn_bittersweet_f0045e72",  # [ ] Bittersweet (9.2s)
    "fn_bizcochito_c4bfdbfe",  # [ ] Bizcochito (16.9s)
    "fn_black_hole_roller_da08912b",  # [W] Black Hole Roller (9.3s)
    "fn_blah_blah_blah_acbbc36b",  # [ ] Blah Blah Blah (7.5s)
    "fn_blanka_backflip_dcb41b85",  # [ ] Blanka Backflip (9.3s)
    "fn_blowin_up_58cec983",  # [ ] Blowin' Up (12.4s)
    "fn_blowing_bubbles_c15dfe1b",  # [ ] Blowing Bubbles (3.7s)
    "fn_bob_s_happy_dance_9461be84",  # [ ] Bob's Happy Dance (8.6s)
    "fn_bobbin_9d3aad87",  # [ ] Bobbin' (1.8s)
    "fn_bodies_fbc8c843",  # [ ] Bodies (7.5s)
    "fn_boney_bounce_ce233766",  # [ ] Boney Bounce (8.8s)
    "fn_boo_box_4da22eea",  # [W] Boo Box (16.5s)
    "fn_boo_d_up_groove_e7b7502a",  # [ ] Boo'd Up Groove (9.1s)
    "fn_boom_boom_bass_b4651953",  # [ ] Boom Boom Bass (8.6s)
    "fn_boop_e702e440",  # [ ] Boop! (5.8s)
    "fn_bossa_boogie_4865073e",  # [ ] Bossa Boogie (14.6s)
    "fn_bounce_wit_it_5904d66d",  # [ ] Bounce Wit' It (8.4s)
    "fn_bouncy_9f1b8713",  # [ ] Bouncy (7.4s)
    "fn_bpm_breakdown_754812f6",  # [ ] BPM Breakdown (18.5s)
    "fn_brain_candy_de02541a",  # [ ] Brain Candy (11.6s)
    "fn_bratty_e6be9b5a",  # [ ] Bratty (16.0s)
    "fn_break_free_54809411",  # [ ] Break Free (6.4s)
    "fn_brite_blade_dance_712094cf",  # [ ] Brite Blade Dance (16.0s)
    "fn_brite_moves_70408a0e",  # [ ] Brite Moves (7.1s)
    "fn_brokenhearted_9a802646",  # [ ] brokenhearted (7.9s)
    "fn_bully_65fceba8",  # [ ] Bully (7.4s)
    "fn_burger_of_the_day_d0b9cc88",  # [ ] Burger of the Day (13.8s)
    "fn_burn_ya_bass_off_4ab33640",  # [ ] Burn Ya Bass Off (11.1s)
    "fn_burning_bridges_ce196db9",  # [ ] Burning Bridges (15.7s)
    "fn_business_up_front_0b2208c5",  # [ ] Business Up Front (15.1s)
    "fn_busy_6ab83f3b",  # [ ] Busy (11.8s)
    "fn_butter_buddy_b7a23f12",  # [ ] Butter Buddy (14.0s)
    "fn_buzz_beat_487eafa8",  # [ ] Buzz Beat (15.7s)
    "fn_buzzin_bf0d71e9",  # [ ] Buzzin' (9.6s)
    "fn_caffeinated_671dd57c",  # [ ] Caffeinated (8.2s)
    "fn_cairo_e6cd79c5",  # [ ] Cairo (9.0s)
    "fn_called_shot_fac5c64a",  # [ ] Called Shot (10.4s)
    "fn_can_t_get_enough_133615dc",  # [ ] Can't Get Enough (4.7s)
    "fn_cannon_spike_ea31e279",  # [ ] Cannon Spike (4.4s)
    "fn_carefree_0d16556c",  # [ ] Carefree (13.9s)
    "fn_cauldron_chill_b909d253",  # [ ] Cauldron Chill (14.8s)
    "fn_chainsaw_dance_49f11ef3",  # [ ] Chainsaw Dance (9.0s)
    "fn_challenge_66e6b37b",  # [ ] Challenge (8.9s)
    "fn_champion_s_celebration_7e5b79b5",  # [ ] Champion's Celebration (3.7s)
    "fn_chase_me_down_72d3c052",  # [ ] Chase Me Down (11.6s)
    "fn_che_che_ffbc2eb2",  # [ ] Che Che (7.6s)
    "fn_chef_s_special_fb6970a1",  # [ ] Chef's Special (8.1s)
    "fn_chest_bump_d7e6a020",  # [ ] Chest Bump (24.3s)
    "fn_chicken_wing_it_53dd5f5b",  # [ ] Chicken Wing It (7.0s)
    "fn_childlike_things_5d717386",  # [ ] Childlike Things (8.3s)
    "fn_choppin_07536a96",  # [ ] Choppin' (15.3s)
    "fn_cicada_1750b90c",  # [ ] Cicada (6.0s)
    "fn_claim_the_throne_8487281b",  # [ ] Claim The Throne (13.3s)
    "fn_clammy_jammer_2b06210a",  # [ ] Clammy Jammer (8.0s)
    "fn_clap_to_it_441de9a6",  # [ ] Clap To It (5.9s)
    "fn_classy_strut_d2a611a4",  # [ ] Classy Strut (7.5s)
    "fn_cleansing_flame_365c9079",  # [ ] Cleansing Flame (16.4s)
    "fn_clicha_a84fc360",  # [ ] cliché (9.8s)
    "fn_clix_groove_f601f88f",  # [ ] Clix Groove (7.9s)
    "fn_close_to_you_8580872f",  # [ ] close to you (7.9s)
    "fn_cluster_s_backstroke_243c510a",  # [W] Cluster's Backstroke (9.3s)
    "fn_come_baby_come_4cf50ce4",  # [ ] Come Baby Come (4.9s)
    "fn_come_inside_of_my_heart_3556e6e1",  # [ ] Come Inside of My Heart (18.1s)
    "fn_committed_832a54f4",  # [ ] Committed (13.6s)
    "fn_company_jig_0aa57d65",  # [ ] Company Jig (7.2s)
    "fn_congratulations_b2d0c29f",  # [ ] Congratulations (8.6s)
    "fn_controller_crew_4fce4b07",  # [ ] Controller Crew (9.3s)
    "fn_crab_walkin_c90c0524",  # [ ] Crab Walkin' (8.5s)
    "fn_criminals_224a8054",  # [ ] Criminals (18.4s)
    "fn_crowning_achievement_eca4abe4",  # [ ] Crowning Achievement (8.6s)
    "fn_cube_cruiser_9f0762e9",  # [W] Cube Cruiser (11.7s)
    "fn_cupid_s_arrow_fb738bfb",  # [ ] Cupid's Arrow (27.3s)
    "fn_cyberdyne_salute_79574834",  # [ ] Cyberdyne Salute (7.6s)
    "fn_cyclo_curl_c33235e3",  # [ ] Cyclo Curl (14.2s)
    "fn_da_dip_2d6fe720",  # [ ] Da' Dip (15.1s)
    "fn_dance_therapy_a1ba6720",  # [ ] Dance Therapy (8.7s)
    "fn_dancin_domino_47a9d556",  # [ ] Dancin' Domino (6.7s)
    "fn_dare_79375bca",  # [ ] DARE (8.4s)
    "fn_dark_side_492b7a09",  # [ ] Dark Side (5.9s)
    "fn_dark_thoughts_45f379b5",  # [ ] Dark Thoughts (5.3s)
    "fn_day_o_e6e99c6a",  # [ ] Day-o (16.1s)
    "fn_death_rockers_de60e481",  # [ ] Death Rockers (9.0s)
    "fn_deep_explorer_70fd0678",  # [ ] Deep Explorer (13.3s)
    "fn_deep_thought_5142bb82",  # [ ] Deep Thought (12.6s)
    "fn_demonic_dab_hop_1b11ec30",  # [ ] Demonic Dab & Hop (14.7s)
    "fn_denial_is_a_river_9f8a6f94",  # [ ] Denial is a River (10.9s)
    "fn_desirable_29de96e4",  # [ ] Desirable (13.6s)
    "fn_destroy_buzz_450d8d47",  # [W] Destroy Buzz (9.6s)
    "fn_destroy_me_69381cf6",  # [ ] Destroy me (8.0s)
    "fn_diamond_throne_9d3baaf2",  # [ ] Diamond Throne (15.8s)
    "fn_diet_pepsi_424e4311",  # [ ] Diet Pepsi (13.3s)
    "fn_dimensional_2b91b019",  # [ ] Dimensional (9.3s)
    "fn_dirtbike_challenge_b7b22ca8",  # [W] Dirtbike Challenge (7.0s)
    "fn_distracted_9aeb93f3",  # [ ] Distracted (6.2s)
    "fn_diva_fever_398fab96",  # [ ] Diva Fever (16.1s)
    "fn_do_your_own_thing_9dee62d7",  # [ ] Do Your Own Thing (9.6s)
    "fn_dogghouse_sleigh_c7d15f37",  # [W] Dogghouse Sleigh (11.4s)
    "fn_down_6ccfdb9f",  # [ ] Down (8.3s)
    "fn_doze_dab_9185caa1",  # [ ] Doze Dab (21.7s)
    "fn_dragon_s_challenge_8013c2e9",  # [ ] Dragon's Challenge (7.5s)
    "fn_dream_stance_0812a775",  # [W] Dream Stance (11.4s)
    "fn_dreamy_keys_5c7664d1",  # [ ] Dreamy Keys (9.1s)
    "fn_droop_5023fef1",  # [ ] Droop (7.4s)
    "fn_drum_roll_8da15f29",  # [ ] Drum Roll (5.9s)
    "fn_dual_serpents_16523937",  # [W] Dual Serpents (13.5s)
    "fn_dust_your_boots_off_50f9414f",  # [ ] Dust Your Boots Off (9.0s)
    "fn_earthquake_0c344071",  # [ ] earthquake (8.1s)
    "fn_elemental_balance_bc3e4ced",  # [W] Elemental Balance (15.0s)
    "fn_empty_out_your_pockets_96822306",  # [ ] Empty Out Your Pockets (10.8s)
    "fn_entranced_30964fb9",  # [ ] Entranced (7.7s)
    "fn_evasive_maneuvers_72279e83",  # [W] Evasive Maneuvers (7.7s)
    "fn_evil_plan_d08959c5",  # [ ] Evil Plan (7.4s)
    "fn_expressionism_99a3908a",  # [ ] Expressionism (10.8s)
    "fn_fame_is_a_gun_f754729f",  # [ ] Fame is a Gun (14.3s)
    "fn_fan_fervor_108b2ad1",  # [ ] Fan Fervor (7.8s)
    "fn_fandangle_80dd3ab4",  # [ ] Fandangle (8.3s)
    "fn_fang_dance_27368359",  # [ ] Fang Dance (10.2s)
    "fn_fantasy_faceoff_cceac421",  # [ ] Fantasy Faceoff (8.2s)
    "fn_fashion_2f7adef9",  # [ ] FaSHioN (6.6s)
    "fn_fast_flex_b27d558d",  # [ ] Fast Flex (9.5s)
    "fn_fast_slow_disco_6f54470a",  # [ ] Fast Slow Disco (17.4s)
    "fn_feel_it_20e5e060",  # [ ] Feel It (9.3s)
    "fn_feelin_royal_50624459",  # [ ] Feelin' Royal (10.0s)
    "fn_femininomenon_6668b1f7",  # [W] Femininomenon (23.6s)
    "fn_fist_bump_1bbe2ad1",  # [ ] Fist Bump (11.4s)
    "fn_flagpole_sitta_230f9e42",  # [W] Flagpole Sitta (14.3s)
    "fn_flash_kick_c58297e4",  # [ ] Flash Kick (9.7s)
    "fn_flexy_64900699",  # [ ] Flexy  (13.5s)
    "fn_fly_to_tokyo_b0fabeba",  # [ ] Fly to Tokyo (6.9s)
    "fn_forget_me_not_58fb4d64",  # [ ] Forget me not (9.9s)
    "fn_freddy_s_coming_e7f4c941",  # [W] Freddy's Coming (4.7s)
    "fn_freewheelin_2e899ab5",  # [W] Freewheelin' (8.5s)
    "fn_full_tilt_bdeea827",  # [W] Full Tilt (0.8s)
    "fn_futw_c29a8311",  # [ ] FUTW (13.6s)
    "fn_gabriela_bced4d6d",  # [ ] Gabriela (20.4s)
    "fn_galaxian_7f927265",  # [ ] GALAXIAN (16.7s)
    "fn_gangsta_walk_400709d9",  # [ ] Gangsta Walk (4.6s)
    "fn_gauntlet_greeting_49addf44",  # [ ] Gauntlet Greeting (20.6s)
    "fn_get_cooked_271e7767",  # [ ] Get Cooked (8.0s)
    "fn_get_h_o_t_9c44c2a1",  # [ ] Get H.O.T. (7.7s)
    "fn_ggum_6317dc0e",  # [ ] GGUM (7.9s)
    "fn_glowstar_802c42d9",  # [ ] Glowstar (6.4s)
    "fn_glowsticks_2bef9ec1",  # [ ] Glowsticks (10.0s)
    "fn_gnarly_762cd9f7",  # [ ] Gnarly (14.6s)
    "fn_go_live_531f741f",  # [ ] Go Live (16.2s)
    "fn_go_with_the_flow_14d64010",  # [ ] Go With the Flow (10.7s)
    "fn_go_87b603dd",  # [ ] GO! (19.5s)
    "fn_goal_6f0a5ee0",  # [W] GOAL! (12.3s)
    "fn_golf_clap_647209fb",  # [ ] Golf Clap (2.7s)
    "fn_good_4_u_671c5496",  # [ ] good 4 u (12.0s)
    "fn_grand_salute_4cfa4b40",  # [ ] Grand Salute (10.3s)
    "fn_groove_destroyer_ccb32491",  # [ ] Groove Destroyer (8.7s)
    "fn_groove_out_77e1502a",  # [ ] Groove Out (15.1s)
    "fn_guardian_s_parade_457ed839",  # [W] Guardian's Parade (13.6s)
    "fn_gwen_step_799e94ba",  # [ ] Gwen-Step (7.6s)
    "fn_hang_on_aadc744b",  # [ ] Hang on (3.3s)
    "fn_hardcourt_hype_ab58b63c",  # [ ] Hardcourt Hype (11.4s)
    "fn_harmony_5a2a4084",  # [ ] Harmony (3.7s)
    "fn_haute_couture_2d7a35e3",  # [ ] Haute Couture (9.9s)
    "fn_headbanger_8d0e36d0",  # [ ] Headbanger (6.9s)
    "fn_hear_me_now_b7225079",  # [ ] Hear Me Now (10.1s)
    "fn_heart_of_a_king_a6505632",  # [W] Heart of a King (5.4s)
    "fn_heart_sign_dee21787",  # [ ] Heart Sign (21.6s)
    "fn_heartbreak_shuffle_8b73fc99",  # [ ] Heartbreak Shuffle (9.1s)
    "fn_heartburst_f8c9f34a",  # [ ] Heartburst (5.1s)
    "fn_heel_click_breakdown_89b6dffd",  # [ ] Heel Click Breakdown (7.3s)
    "fn_helicopter_63d7e317",  # [ ] Helicopter (14.8s)
    "fn_hell_again_e8891cc9",  # [ ] Hell Again (15.0s)
    "fn_hellfire_dance_5b95b794",  # [ ] Hellfire Dance (10.4s)
    "fn_hello_friend_664ca4d1",  # [ ] Hello Friend (3.0s)
    "fn_hello_morning_041ca409",  # [ ] Hello, Morning (12.8s)
    "fn_hero_analysis_588fa1c2",  # [ ] Hero Analysis (10.2s)
    "fn_hero_s_beacon_04ffb9d5",  # [ ] Hero's Beacon (9.6s)
    "fn_hit_it_d7d11568",  # [ ] Hit It (12.8s)
    "fn_hootenanny_f016a8a6",  # [ ] Hootenanny (2.5s)
    "fn_horn_n_hacksaw_e669c5cd",  # [W] Horn 'n Hacksaw (7.1s)
    "fn_hypno_stix_4742c686",  # [ ] Hypno Stix (10.0s)
    "fn_hypnot_eyes_3af2bb18",  # [ ] Hypnot-Eyes (6.3s)
    "fn_i_lied_i_m_sorry_f1d237cb",  # [ ] I Lied, I'm Sorry (8.2s)
    "fn_i_m_a_mystery_ed3a489c",  # [ ] I'm a Mystery (7.7s)
    "fn_i_m_out_aa31fe20",  # [ ] I'm Out (9.2s)
    "fn_i_m_so_atl_72df3bdc",  # [ ] I'm So ATL (12.9s)
    "fn_i_m_the_visual_fe09503b",  # [ ] I'm The Visual (8.3s)
    "fn_ice_sculptor_cd36f133",  # [ ] Ice Sculptor (12.3s)
    "fn_icy_wind_b18a56f5",  # [W] Icy Wind (5.7s)
    "fn_illegal_4184994e",  # [ ] Illegal (20.8s)
    "fn_illusive_4bb284d6",  # [ ] Illusive (8.6s)
    "fn_image_83e0bcc4",  # [ ] Image (8.0s)
    "fn_in_ha_mood_321232e4",  # [ ] In Ha Mood (7.2s)
    "fn_independence_d1f48087",  # [ ] Independence (7.5s)
    "fn_intensity_504360a5",  # [ ] Intensity (5.3s)
    "fn_invisible_stairs_dab408f5",  # [W] Invisible Stairs (6.3s)
    "fn_island_vibes_f5cb658a",  # [ ] Island Vibes (4.9s)
    "fn_it_s_a_go_af0b8d02",  # [ ] It's a Go! (7.0s)
    "fn_it_s_ok_i_m_ok_b27a36c4",  # [ ] It's ok I'm ok (8.9s)
    "fn_it_s_true_26f22ae4",  # [ ] It's True (7.8s)
    "fn_jake_bug_dance_293c5d6f",  # [ ] Jake Bug Dance (3.9s)
    "fn_jake_car_fa66d451",  # [W] Jake Car (10.0s)
    "fn_jazz_hands_44ae9be4",  # [ ] Jazz Hands (4.4s)
    "fn_jt_coming_64b9b443",  # [ ] JT Coming (9.7s)
    "fn_jubilation_59118df5",  # [ ] Jubilation (2.9s)
    "fn_jugglin_9834234f",  # [ ] Jugglin' (6.8s)
    "fn_jukebox_lean_0a27a35a",  # [ ] Jukebox Lean (12.1s)
    "fn_jumbo_popcorn_0fb58475",  # [ ] Jumbo Popcorn (11.0s)
    "fn_just_dance_2_04dd6449",  # [ ] JUST DANCE 2 (7.9s)
    "fn_keep_me_satisfied_ad9cc8cb",  # [ ] Keep Me Satisfied (8.5s)
    "fn_kehlani_916d6162",  # [ ] KEHLANI (12.4s)
    "fn_keyed_up_slide_302a3b41",  # [ ] Keyed Up Slide (7.2s)
]

# --- 71 iconic loop-only dances / emotes (no intro track upstream) ---
NOINTRO_PICKS = [
    "fn_bhangra_boogie_c4c26ac4",  # [ ] Bhangra Boogie (10.8s)
    "fn_boy_s_a_liar_52853a35",  # [ ] Boy's a Liar (7.2s)
    "fn_breakin_fddd6e7d",  # [ ] Breakin' (8.6s)
    "fn_breezy_c2d8e8f3",  # [ ] Breezy (10.5s)
    "fn_bust_a_move_c717b9be",  # [ ] Bust a Move (8.3s)
    "fn_conga_2d888d67",  # [W] Conga (7.9s)
    "fn_copines_295e6509",  # [ ] Copines (10.6s)
    "fn_dance_moves_10dadbd9",  # [ ] Dance Moves (6.8s)
    "fn_deep_end_ce56e340",  # [ ] Deep End (6.1s)
    "fn_don_t_start_now_a3d844d4",  # [ ] Don't Start Now (15.5s)
    "fn_fancy_feet_028e2549",  # [ ] Fancy Feet (4.2s)
    "fn_fist_pump_25925edf",  # [ ] Fist Pump (3.4s)
    "fn_flippin_away_c59e01fe",  # [ ] Flippin' Away (3.7s)
    "fn_flippin_incredible_fc6c65c3",  # [ ] Flippin' Incredible (6.8s)
    "fn_flippin_sexy_31290aad",  # [ ] Flippin' Sexy (3.5s)
    "fn_funky_chicken_c23b356d",  # [ ] Funky Chicken (2.1s)
    "fn_gentleman_s_dab_f41672e3",  # [ ] Gentleman's Dab (4.0s)
    "fn_get_loose_9657bfde",  # [ ] Get Loose (3.9s)
    "fn_goated_85ace012",  # [ ] GOATed (7.8s)
    "fn_hang_loose_392943ab",  # [ ] Hang Loose (3.8s)
    "fn_hiccups_91ea5903",  # [ ] Hiccups (26.8s)
    "fn_hot_cheesy_410fbd4d",  # [ ] Hot & Cheesy (7.8s)
    "fn_hulk_smash_eb07ada1",  # [ ] HULK SMASH! (8.1s)
    "fn_idk_fb99ac86",  # [ ] IDK (4.3s)
    "fn_it_s_a_vibe_1a143d7a",  # [ ] It's a Vibe (5.3s)
    "fn_it_s_dynamite_2b44d3e5",  # [ ] It's Dynamite! (8.4s)
    "fn_jitterbug_0741f170",  # [ ] Jitterbug (8.6s)
    "fn_knee_slapper_d901e6ca",  # [ ] Knee Slapper (10.4s)
    "fn_llamacadabra_f0000073",  # [ ] Llamacadabra (13.7s)
    "fn_make_it_rain_849da919",  # [ ] Make It Rain (5.0s)
    "fn_martial_arts_master_caa1e1c1",  # [ ] Martial Arts Master (7.3s)
    "fn_mashed_potato_69c02f6b",  # [ ] Mashed Potato (7.5s)
    "fn_master_of_puppets_0d282478",  # [ ] Master of Puppets (5.6s)
    "fn_mic_drop_1b674870",  # [ ] Mic Drop (5.8s)
    "fn_mime_time_e07dc6bc",  # [ ] Mime Time (12.3s)
    "fn_mind_blown_bd913e1d",  # [ ] Mind Blown (4.1s)
    "fn_moon_bounce_064b1da6",  # [W] Moon Bounce (2.0s)
    "fn_night_out_36f08e4c",  # [ ] Night Out (7.1s)
    "fn_old_school_d3429dbb",  # [ ] Old School  (3.9s)
    "fn_peace_out_979633c0",  # [ ] Peace Out (5.7s)
    "fn_pelaatms_air_punch_6659962c",  # [ ] Pelé’s Air Punch (2.3s)
    "fn_potted_groot_dance_abbcd8f1",  # [ ] Potted Groot Dance (9.7s)
    "fn_pump_up_the_jam_7aa94fae",  # [ ] Pump up the Jam (7.6s)
    "fn_raise_the_roof_70e45492",  # [ ] Raise The Roof (4.7s)
    "fn_rock_out_d407b512",  # [ ] Rock Out (10.1s)
    "fn_savage_fba46b63",  # [ ] Savage (11.4s)
    "fn_say_so_4f93aa99",  # [ ] Say So (8.6s)
    "fn_showtime_5b97f86a",  # [ ] Showtime (7.6s)
    "fn_snow_day_ffb79b87",  # [ ] Snow Day (14.7s)
    "fn_summoning_jutsu_a908d551",  # [ ] Summoning Jutsu (5.7s)
    "fn_surfin_bird_2bcc4416",  # [ ] Surfin' Bird (7.3s)
    "fn_sway_79385ff4",  # [ ] Sway (15.9s)
    "fn_sweet_victory_c0e944e5",  # [ ] Sweet Victory (5.6s)
    "fn_take_the_cake_0c9d6dcc",  # [ ] Take The Cake (8.7s)
    "fn_the_crane_kick_4f903ddd",  # [ ] The Crane Kick (5.0s)
    "fn_the_dance_laroi_2e9320f3",  # [ ] The Dance LAROI (11.3s)
    "fn_the_pollo_dance_2df87bf5",  # [ ] The Pollo Dance (9.9s)
    "fn_the_renegade_72209828",  # [ ] The Renegade (12.9s)
    "fn_the_rick_dance_185947f9",  # [ ] The Rick Dance (9.7s)
    "fn_toosie_slide_ed62a0d1",  # [ ] Toosie Slide (5.9s)
    "fn_twist_2568daf1",  # [ ] Twist (11.0s)
    "fn_u_can_t_c_me_29375541",  # [ ] U Can't C Me (7.2s)
    "fn_viking_war_cry_cf1c4bc6",  # [ ] Viking War Cry (3.3s)
    "fn_we_are_venom_9877f9c5",  # [ ] We are Venom (5.6s)
    "fn_whirlwind_ba40ef84",  # [ ] Whirlwind (7.8s)
    "fn_wiggle_cc5b548c",  # [ ] Wiggle (3.2s)
    "fn_winner_de3c8b83",  # [ ] Winner! (15.3s)
    "fn_work_it_563efff0",  # [ ] Work It (7.6s)
    "fn_work_it_out_923d974c",  # [ ] Work It Out (6.3s)
    "fn_wu_tang_is_forever_540b846e",  # [ ] Wu-Tang is Forever (5.3s)
    "fn_xylo_bone_fb887bf5",  # [ ] Xylo-bone (10.0s)
]

EXTRA_PICKS = INTRO_PICKS + NOINTRO_PICKS
WANTED = BASE_PICKS + EXTRA_PICKS

if __name__ == '__main__':
    d = json.load(open(os.path.join(BASE, 'candidates.json'), encoding='utf-8'))
    cand = {r['id']: r for r in d['candidates']}
    print('wanted:', len(WANTED), 'unique:', len(set(WANTED)), 'base:', len(BASE_PICKS), 'extra:', len(EXTRA_PICKS))
    missing = [x for x in WANTED if x not in cand]
    print('not in clean candidates:', missing)
    rows = [cand[x] for x in WANTED if x in cand]
    print('with intro:', sum(bool(r['has_intro']) for r in rows), 'no intro:', sum(not r['has_intro'] for r in rows))
    print('traversal:', sum(r['move'] for r in rows), 'stationary:', sum(not r['move'] for r in rows))
    print('total loop seconds', round(sum(r['loop_s'] for r in rows), 1))
