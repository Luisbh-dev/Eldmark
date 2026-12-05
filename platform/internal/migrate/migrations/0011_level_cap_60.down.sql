-- Back to the cap-40 curve: XP above its total (783780) is brought to it and the level is recomputed from it.

alter table character_progress drop constraint character_progress_level_check;

update character_progress set xp_total = 783780 where xp_total > 783780;

update character_progress cp
set level = coalesce((
  select max(t.level)
  from (values
    (1, 0), (2, 500), (3, 1150), (4, 2100), (5, 3470), (6, 5350), (7, 7820), (8, 10960), (9, 14830), (10,
    19510), (11, 25060), (12, 31530), (13, 38990), (14, 47480), (15, 57070), (16, 67800), (17, 79720), (18,
    92890), (19, 107350), (20, 123140), (21, 140320), (22, 158920), (23, 178990), (24, 200570), (25,
    223710), (26, 248440), (27, 274810), (28, 302860), (29, 332620), (30, 364130), (31, 397430), (32,
    432560), (33, 469560), (34, 508460), (35, 549300), (36, 592110), (37, 636930), (38, 683790), (39,
    732730), (40, 783780)
  ) as t(level, total)
  where t.total <= cp.xp_total), 1);

alter table character_progress add constraint character_progress_level_check check (level between 1 and 40);
