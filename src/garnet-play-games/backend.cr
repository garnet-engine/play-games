require "garnet-services"
require "./bridge"

module Garnet::PlayGames
  # Google Play Games Services v2 provider implementing `Garnet::Services::Backend`.
  class Backend < Garnet::Services::Backend
    PROVIDER = "play_games"

    CAPS = Garnet::Services::Capabilities.new(
      achievements: true,
      stats: true,
      leaderboards: true,
      cloud_storage: true,
      rich_presence: false,
      invites: false,
      entitlements: false,
      virtual_keyboard: false,
      text_filter: false,
      multi_user: false,
      overlay: false
    )

    getter bridge : Bridge
    @events = [] of Garnet::Services::ServiceEvent
    @achievements = {} of String => Garnet::Services::AchievementState
    @events_totals = {} of String => Int64
    @boards = {} of String => Array(Garnet::Services::LeaderboardEntry)
    @snapshot_descriptions = {} of String => String

    def initialize(@bridge : Bridge)
    end

    def provider_name : String
      PROVIDER
    end

    def capabilities : Garnet::Services::Capabilities
      CAPS
    end

    # Play Games-specific: requests an OAuth 2.0 server-side auth code for
    # backend verification (Play Integrity / dedicated game server auth).
    def request_server_auth_code(server_client_id : String, *, force_refresh : Bool = false) : Garnet::Services::ServiceRequest(String)
      if code = @bridge.request_server_auth_code(server_client_id, force_refresh)
        return Garnet::Services::ServiceRequest(String).completed(code) unless code.empty?
      end
      Garnet::Services::ServiceRequest(String).failed(:auth_failed, "Failed to obtain Play Games server auth code")
    end

    # Play Games-specific: increments a Play Games Event counter.
    def increment_event(event_id : String, amount : Int32 = 1) : Bool
      return false if amount <= 0
      ok = @bridge.increment_event(event_id, amount)
      @events_totals[event_id] = @events_totals.fetch(event_id, 0_i64) + amount if ok
      ok
    end

    # Associates human-readable metadata description with a Saved Games slot.
    def set_snapshot_description(slot : String, description : String) : Nil
      @snapshot_descriptions[slot] = description
    end

    def tick(dt : Float32) : Nil
      _ = dt
    end

    def drain_events : Array(Garnet::Services::ServiceEvent)
      drained = @events.dup
      @events.clear
      drained
    end

    def local_users : Array(Garnet::Services::LocalUser)
      return [] of Garnet::Services::LocalUser unless @bridge.authenticated?
      pid = @bridge.player_id
      return [] of Garnet::Services::LocalUser if pid.empty?
      name = @bridge.display_name
      name = "PlayGamesPlayer" if name.empty?
      [Garnet::Services::LocalUser.new(0, Garnet::Services::UserId.new(PROVIDER, pid), name, true, 0)]
    end

    def sign_in(user_index : Int32 = 0) : Garnet::Services::ServiceRequest(Garnet::Services::LocalUser)
      _ = user_index
      @bridge.sign_in
      if user = primary_user
        @events << Garnet::Services::UserChanged.new(user)
        Garnet::Services::ServiceRequest(Garnet::Services::LocalUser).completed(user)
      else
        Garnet::Services::ServiceRequest(Garnet::Services::LocalUser).failed(:not_signed_in, "Play Games sign-in did not complete")
      end
    end

    def unlock_achievement(native_id : String, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      ok = @bridge.unlock_achievement(native_id)
      if ok
        was_unlocked = @achievements[native_id]?.try(&.unlocked?) || false
        @achievements[native_id] = Garnet::Services::AchievementState.new(native_id, true, 100_f32, Time.utc)
        if !was_unlocked && (resolved = user || primary_user)
          @events << Garnet::Services::AchievementUnlocked.new(native_id, resolved)
        end
      end
      Garnet::Services::ServiceRequest(Bool).completed(ok)
    end

    def set_achievement_progress(native_id : String, percent : Float32,
                                 user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      clamped = percent.clamp(0_f32, 100_f32)
      return unlock_achievement(native_id, user) if clamped >= 100_f32
      prev = @achievements[native_id]?.try(&.progress) || 0_f32
      steps = (clamped - prev).round.to_i
      ok = steps > 0 ? @bridge.increment_achievement(native_id, steps) : true
      if ok && clamped > prev
        @achievements[native_id] = Garnet::Services::AchievementState.new(native_id, false, clamped, nil)
      end
      Garnet::Services::ServiceRequest(Bool).completed(ok)
    end

    def increment_stat(native_id : String, delta : Int64, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Int64)
      _ = user
      amount = delta.to_i32
      if amount > 0 && increment_event(native_id, amount)
        Garnet::Services::ServiceRequest(Int64).completed(@events_totals[native_id])
      else
        Garnet::Services::ServiceRequest(Int64).failed(:event_error, "Play Games event increment requires positive delta")
      end
    end

    def query_achievements(user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Array(Garnet::Services::AchievementState))
      _ = user
      Garnet::Services::ServiceRequest(Array(Garnet::Services::AchievementState)).completed(@achievements.values.sort_by!(&.id))
    end

    def submit_score(native_board : String, score : Int64, context : Bytes? = nil,
                     user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      ok = @bridge.submit_score(native_board, score)
      if ok && (resolved = user || primary_user)
        entries = (@boards[native_board] ||= [] of Garnet::Services::LeaderboardEntry)
        entries.reject! { |entry| entry.user_id == resolved.id }
        entries << Garnet::Services::LeaderboardEntry.new(1, resolved.id, resolved.display_name, score, context)
        entries.sort_by! { |entry| -entry.score }
        @boards[native_board] = entries.map_with_index do |entry, idx|
          Garnet::Services::LeaderboardEntry.new(idx + 1, entry.user_id, entry.display_name, entry.score, entry.context)
        end
      end
      Garnet::Services::ServiceRequest(Bool).completed(ok)
    end

    def fetch_scores(native_board : String, scope : Garnet::Services::LeaderboardScope = Garnet::Services::LeaderboardScope::Global,
                     range_start : Int32 = 1, range_count : Int32 = 25,
                     user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Array(Garnet::Services::LeaderboardEntry))
      _ = {scope, user}
      entries = @boards[native_board]? || [] of Garnet::Services::LeaderboardEntry
      start = {range_start - 1, 0}.max
      slice = start < entries.size ? entries[start, range_count] : [] of Garnet::Services::LeaderboardEntry
      Garnet::Services::ServiceRequest(Array(Garnet::Services::LeaderboardEntry)).completed(slice)
    end

    def cloud_write(slot : String, data : Bytes, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Garnet::Services::SaveSlotInfo)
      _ = user
      desc = @snapshot_descriptions.fetch(slot, slot)
      if @bridge.write_snapshot(slot, data, desc)
        Garnet::Services::ServiceRequest(Garnet::Services::SaveSlotInfo).completed(
          Garnet::Services::SaveSlotInfo.new(slot, data.size.to_i64, Time.utc)
        )
      else
        Garnet::Services::ServiceRequest(Garnet::Services::SaveSlotInfo).failed(:io_error, "Play Games snapshot write failed for #{slot.inspect}")
      end
    end

    def cloud_read(slot : String, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bytes)
      _ = user
      if data = @bridge.read_snapshot(slot)
        Garnet::Services::ServiceRequest(Bytes).completed(data)
      else
        Garnet::Services::ServiceRequest(Bytes).failed(:not_found, "Play Games snapshot #{slot.inspect} not found")
      end
    end

    def cloud_delete(slot : String, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      _ = user
      Garnet::Services::ServiceRequest(Bool).completed(@bridge.delete_snapshot(slot))
    end

    def cloud_list(user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Array(Garnet::Services::SaveSlotInfo))
      _ = user
      now = Time.utc
      list = @bridge.list_snapshots.map { |(slot, size)| Garnet::Services::SaveSlotInfo.new(slot, size, now) }
      Garnet::Services::ServiceRequest(Array(Garnet::Services::SaveSlotInfo)).completed(list)
    end

    def set_presence(key : String, tokens : Hash(String, String) = {} of String => String,
                     user : Garnet::Services::LocalUser? = nil) : Nil
      _ = {key, tokens, user}
    end

    def clear_presence(user : Garnet::Services::LocalUser? = nil) : Nil
      _ = user
    end

    def owns_entitlement?(native_id : String, user : Garnet::Services::LocalUser? = nil) : Bool
      _ = {native_id, user}
      false
    end

    def request_text_input(options : Garnet::Services::TextInputOptions = Garnet::Services::TextInputOptions.new,
                           user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Garnet::Services::TextInputResult)
      _ = {options, user}
      Garnet::Services::ServiceRequest(Garnet::Services::TextInputResult).failed(:unsupported, "Use Android IME text input")
    end

    def filter_text(text : String, user : Garnet::Services::LocalUser? = nil) : String
      _ = user
      text
    end
  end
end
