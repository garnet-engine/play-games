require "spec"
require "../src/garnet-play-games"

private class FakePlayGamesBridge < Garnet::PlayGames::Bridge
  property? authenticated : Bool = false
  property fake_id = "pgs_player_99"
  property fake_name = "AndroidGamer"
  property fake_auth_code = "4/0AeanS0_test_token"
  getter unlocked = Set(String).new
  getter increments = {} of String => Int32
  getter events = {} of String => Int32
  getter scores = {} of String => Int64
  getter snapshots = {} of String => Tuple(Bytes, String)

  def player_id : String
    @fake_id
  end

  def display_name : String
    @fake_name
  end

  def sign_in : Nil
    @authenticated = true
  end

  def unlock_achievement(achievement_id : String) : Bool
    @unlocked << achievement_id
    true
  end

  def increment_achievement(achievement_id : String, steps : Int32) : Bool
    @increments[achievement_id] = @increments.fetch(achievement_id, 0) + steps
    true
  end

  def increment_event(event_id : String, amount : Int32) : Bool
    @events[event_id] = @events.fetch(event_id, 0) + amount
    true
  end

  def submit_score(leaderboard_id : String, score : Int64) : Bool
    @scores[leaderboard_id] = score
    true
  end

  def write_snapshot(slot : String, data : Bytes, description : String) : Bool
    @snapshots[slot] = {data.dup, description}
    true
  end

  def read_snapshot(slot : String) : Bytes?
    @snapshots[slot]?.try(&.[0].dup)
  end

  def delete_snapshot(slot : String) : Bool
    !@snapshots.delete(slot).nil?
  end

  def list_snapshots : Array(Tuple(String, Int64))
    @snapshots.map { |slot, pair| {slot, pair[0].size.to_i64} }
  end

  def request_server_auth_code(server_client_id : String, force_refresh : Bool) : String?
    _ = {server_client_id, force_refresh}
    @authenticated ? @fake_auth_code : nil
  end
end

describe "Garnet::PlayGames backend" do
  it "signs in, unlocks/increments achievements, submits scores, writes Saved Games snapshots, and requests server auth codes" do
    bridge = FakePlayGamesBridge.new
    manifest = Garnet::Services::ServiceManifest.new(
      achievements: {"first_win" => {"play_games" => "CgkI_ACH_1"}},
      stats: {"coins" => {"play_games" => "CgkI_EVT_1"}},
      leaderboards: {"high_score" => {"play_games" => "CgkI_LB_1"}}
    )
    backend = Garnet::PlayGames::Backend.new(bridge)
    client = Garnet::Services::Client.new(backend, manifest)

    user = client.sign_in.value!
    user.id.to_s.should eq("play_games:pgs_player_99")

    client.set_achievement_progress("first_win", 30_f32).value!.should be_true
    bridge.increments["CgkI_ACH_1"].should eq(30)
    client.unlock_achievement("first_win").value!.should be_true
    bridge.unlocked.includes?("CgkI_ACH_1").should be_true

    client.increment_stat("coins", 25).value!.should eq(25_i64)
    bridge.events["CgkI_EVT_1"].should eq(25)

    client.submit_score("high_score", 8800_i64).value!.should be_true
    bridge.scores["CgkI_LB_1"].should eq(8800_i64)
    client.fetch_scores("high_score").value!.first.score.should eq(8800_i64)

    backend.set_snapshot_description("slot0", "Chapter 3 Harbor")
    client.cloud_write("slot0", "pgs-snapshot".to_slice).completed?.should be_true
    bridge.snapshots["slot0"][1].should eq("Chapter 3 Harbor")
    String.new(client.cloud_read("slot0").value!).should eq("pgs-snapshot")
    client.cloud_delete("slot0").value!.should be_true

    auth = backend.request_server_auth_code("12345.apps.googleusercontent.com", force_refresh: true)
    auth.value!.should eq("4/0AeanS0_test_token")

    events = client.drain_events
    events.any? { |event| event.is_a?(Garnet::Services::AchievementUnlocked) && event.id == "first_win" }.should be_true
  end
end
