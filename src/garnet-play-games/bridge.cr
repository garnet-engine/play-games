module Garnet::PlayGames
  # Platform bridge abstraction wrapping Android Play Games Services v2
  # (`native/play_games_jni.c` + `GarnetPlayGamesBridge.java`) and allowing
  # deterministic test doubles on desktop CI.
  abstract class Bridge
    abstract def authenticated? : Bool
    abstract def player_id : String
    abstract def display_name : String
    abstract def sign_in : Nil

    abstract def unlock_achievement(achievement_id : String) : Bool
    abstract def increment_achievement(achievement_id : String, steps : Int32) : Bool
    abstract def increment_event(event_id : String, amount : Int32) : Bool
    abstract def submit_score(leaderboard_id : String, score : Int64) : Bool

    abstract def write_snapshot(slot : String, data : Bytes, description : String) : Bool
    abstract def read_snapshot(slot : String) : Bytes?
    abstract def delete_snapshot(slot : String) : Bool
    abstract def list_snapshots : Array(Tuple(String, Int64))

    abstract def request_server_auth_code(server_client_id : String, force_refresh : Bool) : String?
  end
end
