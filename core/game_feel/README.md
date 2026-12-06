# Game Feel：音效、畫面震動

讓遊戲「有感覺」的小效果。**拖到任何東西底下，在檢查器選「跟著爸爸的哪個訊號」**，不用寫程式、不用連訊號。
訊號帶什麼參數都接得起來。

| 效果 | 場景 | 檢查器 |
| --- | --- | --- |
| 音效 | `sound_on_signal.tscn` | 音檔（直接拖，不用登記）、音量、音高隨機 |
| 畫面震動 | `screen_shake.tscn` | 震多大（像素）、震多久（秒）；震的是現在的鏡頭 |

共通欄位：

- **Trigger Signal**：爸爸發出這個訊號時播放（下拉會列出爸爸有的訊號）。空著＝不自動播，程式裡呼叫 `play()`
- **Enabled**：總開關

例：

- 撿東西有聲音：在金幣底下放 `sound_on_signal.tscn`，音檔拖 `sounds/coin.wav`，Trigger Signal 選 `body_entered`
- 被打到畫面震：在玩家的血條底下放 `screen_shake.tscn`，Trigger Signal 選 `health_changed`

程式裡直接震：`ScreenShake.shake(12.0, 0.3)`。

內建音效在 `sounds/`（CC0，自己合成的）：跳、落地、受傷、爆炸、撿東西、金幣、雷射、嗶。

**連線遊戲**：效果每台自己播，不用同步。只想讓「被撞的那個人」的畫面震，就在程式裡判斷 `player.is_me()` 再呼叫 `ScreenShake.shake()`。
