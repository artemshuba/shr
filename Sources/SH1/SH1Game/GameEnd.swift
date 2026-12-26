/// Why a game is over. Both ways go through Game_WarmBoot.
package enum GameEnd: Sendable {
    /// SysState_GameOver_Update: Harry is dead, and the main menu follows.
    case death
    /// GameState_ItemScreens_Update: the results have been seen, and the first movie follows.
    case finished
}
