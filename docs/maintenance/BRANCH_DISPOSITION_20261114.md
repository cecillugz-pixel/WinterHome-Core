# 旧分支逐项处置（2026-11-14）

这些是历史快照的处置记录，不是继续开发的分支计划。唯一主线为main。

| 原分支 | 盘点头提交 | 处置依据 |
|---|---|---|
| `audit/title-recovery-20261114-test` | `502114386ca828067dbb1d33647cd4b2ded179bc` | 调查候选仅包含四份称号核心文件，与起点main已核对；不保留新的调查开发线，归档。 |
| `cleanup/remove-low-price-listing-recycle-0.9.13` | `320ed8b3b4b1d45fdaa346136614f2aa22554b32` | 最终删除方案已在当前main整合，含运行文件和翻译；旧分支归档。 |
| `delivery-contribution-recovery-20261104` | `11dfbf392fb1cd9db6fbaef083694edea07b159e` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `download-v0.9.7` | `fdafe1be15c8edb59dcbe43d4b166f3bad9360b6` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `feature/market-recycle-wakeup-0.9.13-rc` | `ea2c142cb749a86a70493728fe8560917de5c59d` | 唤醒优化被后续最终删除决定取代，PR5已关闭，归档。 |
| `feature/title-center-background-0.9.12-test` | `16740a2832f22da2166e4f9c5c7c097f3cf4acae` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `feature/title-frame-synced-plaque-0.9.12-test` | `efcfa24b48833dac8270a7fb8ea34167ae60c596` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `feature/title-honor-plaque-0.9.12-test` | `754b0c0f5177296d5fc07783a92530be2671dfe8` | 定稿称号与技能成果按f73c9717核对并保留，旧分支归档。 |
| `feature/title-native-nameplate-prototype-0.9.12` | `a9db346fe239cb33f9378f3c57e5fa873cdcaf53` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `feature/title-postrender-inversezoom-0.9.12-test` | `2c10fce65952387a34e01fdd22d774640b753870` | 定稿称号与技能成果按f73c9717核对并保留，旧分支归档。 |
| `feature/title-render-frame-snapshot-0.9.12-test` | `1fdf12f0acf439cb83d786da779d1ec9694827fd` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `feature/title-ui-pass-zoomlock-0.9.12` | `2e3daaec67a0df748615638bd3e46db442e28490` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `feature/title-zoom-anchor-fix-0.9.12` | `6c0ddded4e599fd01ee1c18e9fc5d2e98b130e49` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `feature/weekly-claim-prelaunch-guard-0.9.12` | `8104eaf8c6175e8fadce512f09a9bb3a78b45958` | 用户已否定领奖限制，分支末端含撤销；不重引该行为，归档。 |
| `feature/world-events-preview-v0.1.0` | `3ce951443d4dd22f16d2cab797e75e2db44583e7` | 历史预览快照，独立世界事件项目继续由其自身工程维护；Core不导入另一模组的运行实现，快照归档。 |
| `guild-contribution-recovery-local-20261104` | `6611f2e25d61e2f793e54653f5857dc124313b9c` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `guild-weekly-config-r12-20261103` | `40d1ead48ec9e1288fad1b6676de3320b869db75` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `hotfix/guild-weekly-rollover-legacy-tokens-20261109` | `d04b4cb6b3e25d0fef2ac76defc295a80858feb6` | 两份服务端修复及回归检查已整合；其称号/技能副本以各自定稿文件为准。 |
| `hotfix/title-framestate-bridge-spam-0.9.12` | `e9303fdf98aa71ffc83f0e4cd7dd25a7cdfd7a78` | 历史替代实现，不能以分支名认定定稿；保留f73c9717渲染，不重引已否定的缩放/前缀/frameState方案，原稿归档。 |
| `main` | `d77772e957acbb52ecf8f737c6cb37057e7c3407` | 唯一持续开发与交付主线，正常向前提交。 |
| `maintenance/phase2-legacy-and-events-20261108` | `b1c8a1f370520a93e037d1c7ac2b42d64430df54` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `maintenance/repository-audit-20261108` | `186fb436f252d8032572151b96642e24bfa542a2` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `release-assets-v0.9.7` | `497e9e3144118fdf3f4798afddd6d9a96efa2c6b` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `source-only-guild-auto-merge-20261105` | `ad297af97e4dda7903890e21d59bcdfbb1964145` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `titles-config-r12-20261103` | `94e0bd5c90154f3c246398b61801d05f57031883` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `work` | `2e196bcf80b5fc7c631264a329ae9ac41ad97006` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-admin-title-grant-r18-20261104` | `1129563f808adc4a16f732601290b1a531b06a46` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-character-contributions-r17-20261104` | `44a5e6476342bf871e3e19bbe489d31ace9449af` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-guild-r5-20261103` | `ee1d8cd4b7a1260b0ec4102a08c4da4bf25b1e4a` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-latest` | `1d3f9fa8adb062c6869327e3986e64eea0f81f80` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-login-recovery-r16-20261104` | `1c85f89b5762fa98752cd379c351ed8d3bbef4eb` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-manual-recovery-r15-20261104` | `25010241e84a150c453056da3d1843bbebb3549c` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-profile-r4-20261103` | `816146bc72310e2a6eeef152c4beae9a4d480981` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-progression-r3-20261103` | `c5f85d936b7fb1a01fa5d8b3e9c494061e165a1b` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-progression-test-20261102-r2` | `478f87e906986f2fe9a2c7b6cb9dfb1476e3e70e` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-recovery-r14-20261104` | `c4bb1d187a80052551694f2bf4edf5334557b0fc` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-rewards-r7-20261103` | `93ab617da1e9ae371fa4e935207a2c59867612a5` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-titles-r8-20261103` | `651b0f880094068a43abfa2fab9eb98ef049532c` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-titles-r9-20261103` | `2a3ac0478942914be6d24c79081cec56a06ee474` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-ui-r6-20261103` | `05d25adc83b49193f75d2b5792d1b5cb6d45a4d0` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-unified-r10-20261103` | `695000d6c8247ce076af1e158260014b1edc1e80` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-unified-r11-20261103` | `382b67ba52761bbde37c5eb8593c0dd46dba5971` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-unified-r12-20261103` | `19841ac1241847318f47f33cf0cacc48106fb9c8` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-unified-r13-20261103` | `62f701a8c76a1951d8892c178303230fc25977eb` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.1` | `70e3b6216772aa1ee630f736ac51cf275fbefc61` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.2` | `816a17ee8149546b34b5eb31642f070667e71e3a` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.3` | `b7ef2a0e5d10e1f5cb28c0d61493e22e2fb79dbe` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.4` | `081cf5b5e665cbdcfbaff3b5cffd53ac75199385` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.5` | `e622b78a545337da84a6f6eb1f95d51d06ff809f` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.6` | `8992a3059f35c31b7b7aef8bede4298b94c87b1d` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
| `workshop-v0.9.7` | `785896d1b96b1c33700a3aee3f8136ca12b6fd03` | 历史交付/维护快照；归档保留全部提交，后续仅从最新main构建。 |
