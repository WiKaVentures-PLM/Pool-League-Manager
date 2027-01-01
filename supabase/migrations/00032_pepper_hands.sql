-- Pepper is scored hand by hand, to 42. Each hand has a bid and the tricks the
-- bidding team took; the score is worked out here. Whoever is ahead once someone
-- reaches 42 wins the game, which is then recorded like any other.

-- How a game is scored while it is played. Null when only the result is entered.
ALTER TABLE public.game_types ADD COLUMN scoring text CHECK (scoring IN ('pepper'));
UPDATE public.game_types SET scoring = 'pepper', target = 42,
  rules = 'Play to 42. A team that makes its bid scores the tricks it took, and one that misses loses what it bid. The other team scores its own tricks. Little pepper is a call to take them all; big pepper is the same for double.'
WHERE id = 'b3d1c2a8-94e7-4f6d-8a1b-60c9d4be5a22';

-- bidder and other are entries. game_id is null while the game is being played.
CREATE TABLE public.card_hands (
  -- Made by the app, so sending a hand twice counts once
  id uuid PRIMARY KEY,
  event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
  game_id uuid REFERENCES public.games(id) ON DELETE CASCADE,
  number smallint NOT NULL,
  bidder smallint NOT NULL,
  other smallint NOT NULL CHECK (other <> bidder),
  call text NOT NULL CHECK (call IN ('bid', 'little', 'big')),
  bid smallint NOT NULL,
  taken smallint NOT NULL,
  tricks smallint NOT NULL,
  bidder_points smallint NOT NULL,
  other_points smallint NOT NULL,
  recorded_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX card_hands_event_idx ON public.card_hands (event_id);
CREATE INDEX card_hands_game_idx ON public.card_hands (game_id);
CREATE INDEX card_hands_recorded_by_idx ON public.card_hands (recorded_by);

-- Read through event_view and written through the functions below
ALTER TABLE public.card_hands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.card_hands FROM anon, authenticated;

-- What a team has in the game these two are playing. Internal.
CREATE FUNCTION public.hands_score(p_event_id uuid, p_entry int, p_other int)
RETURNS int LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(sum(CASE WHEN bidder = p_entry THEN bidder_points ELSE other_points END), 0)::int
  FROM card_hands WHERE event_id = p_event_id AND game_id IS NULL
    AND bidder IN (p_entry, p_other) AND other IN (p_entry, p_other)
$$;

-- The game is on again. If its last hand ended it, that hand is taken back. Internal.
CREATE FUNCTION public.reopen_hands(p_game_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM game_sides s WHERE s.game_id = p_game_id AND s.score IS DISTINCT FROM
      (SELECT sum(CASE WHEN h.bidder = s.entry THEN h.bidder_points ELSE h.other_points END) FROM card_hands h WHERE h.game_id = p_game_id)
  ) THEN
    DELETE FROM card_hands WHERE game_id = p_game_id AND number = (SELECT max(number) FROM card_hands WHERE game_id = p_game_id);
  END IF;
  UPDATE card_hands SET game_id = NULL WHERE game_id = p_game_id;
END;
$$;

-- ── As before, and a finished game keeps its hands ───────────────────────

CREATE OR REPLACE FUNCTION public.record_rack(p_game_id uuid, p_number int, p_side int,
  p_winner_score int DEFAULT NULL, p_loser_score int DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event((SELECT event_id FROM games WHERE id = p_game_id));
  v_score int;
BEGIN
  IF EXISTS (SELECT 1 FROM racks WHERE game_id = p_game_id AND number = p_number) THEN
    IF EXISTS (SELECT 1 FROM racks WHERE game_id = p_game_id AND number = p_number AND side = p_side
               AND recorded_by = auth_profile_id()) THEN RETURN; END IF;
    RAISE EXCEPTION 'Someone already scored this rack';
  END IF;
  IF v_event.kind NOT IN ('match', 'tournament') OR v_event.status <> 'active' OR p_side NOT IN (1, 2)
    OR p_number IS DISTINCT FROM 1 + (SELECT count(*) FROM racks WHERE game_id = p_game_id)
    OR NOT EXISTS (SELECT 1 FROM games WHERE id = p_game_id AND status = 'scheduled')
    OR EXISTS (SELECT 1 FROM game_sides WHERE game_id = p_game_id AND entry IS NULL) THEN
    RAISE EXCEPTION 'The score has changed. Check it and try again';
  END IF;

  PERFORM check_final_score(v_event, p_winner_score, p_loser_score);
  INSERT INTO racks (game_id, number, side, recorded_by) VALUES (p_game_id, p_number, p_side, auth_profile_id());
  UPDATE game_sides SET score = score + 1 WHERE game_id = p_game_id AND side = p_side RETURNING score INTO v_score;
  IF v_score >= (CASE v_event.format WHEN 'single' THEN 1 WHEN 'race_to' THEN v_event.target ELSE (v_event.target + 1) / 2 END) THEN
    UPDATE game_sides SET won = side = p_side WHERE game_id = p_game_id;
    IF has_final_score(v_event) THEN
      UPDATE game_sides SET score = CASE WHEN side = p_side THEN p_winner_score ELSE p_loser_score END WHERE game_id = p_game_id;
    END IF;
    UPDATE games SET status = 'completed', completed_at = now(), recorded_by = auth_profile_id() WHERE id = p_game_id;
    UPDATE card_hands h SET game_id = p_game_id WHERE h.event_id = v_event.id AND h.game_id IS NULL
      AND (SELECT array_agg(s.entry::int) FROM game_sides s WHERE s.game_id = p_game_id) @> ARRAY[h.bidder, h.other]::int[];
    PERFORM advance_game(p_game_id);
    PERFORM settle_event(v_event.id);
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.undo_rack(p_game_id uuid, p_number int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event((SELECT event_id FROM games WHERE id = p_game_id));
  v_rack racks%ROWTYPE;
  v_game games%ROWTYPE;
BEGIN
  SELECT * INTO v_game FROM games WHERE id = p_game_id;
  SELECT * INTO v_rack FROM racks WHERE game_id = p_game_id ORDER BY number DESC LIMIT 1;
  IF v_rack.number IS DISTINCT FROM p_number THEN RAISE EXCEPTION 'The score has changed. Check it and try again'; END IF;
  IF NOT can_change_result(v_event.id, v_rack.recorded_by) THEN RAISE EXCEPTION 'Ask an owner or manager to change this score'; END IF;
  IF v_event.ended_early THEN RAISE EXCEPTION 'This event is over'; END IF;

  PERFORM log_correction(p_game_id);
  IF v_game.status = 'completed' THEN
    PERFORM retract_side(v_game.winner_game, v_game.winner_side);
    PERFORM retract_side(v_game.loser_game, v_game.loser_side);
    PERFORM reopen_hands(p_game_id);
    UPDATE games SET status = 'scheduled', completed_at = NULL, recorded_by = NULL WHERE id = p_game_id;
    UPDATE game_sides SET won = NULL WHERE game_id = p_game_id;
  END IF;
  DELETE FROM racks WHERE game_id = p_game_id AND number = p_number;
  UPDATE game_sides SET score = CASE WHEN v_event.format = 'single' THEN 0 ELSE score - (side = v_rack.side)::int END WHERE game_id = p_game_id;
  PERFORM settle_event(v_event.id);
END;
$$;

CREATE OR REPLACE FUNCTION public.retract_side(p_game_id uuid, p_side int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_game games%ROWTYPE;
BEGIN
  IF p_game_id IS NULL THEN RETURN; END IF;
  SELECT * INTO v_game FROM games WHERE id = p_game_id;
  IF v_game.status = 'completed' OR EXISTS (SELECT 1 FROM racks WHERE game_id = p_game_id)
    OR EXISTS (SELECT 1 FROM card_hands h WHERE h.event_id = v_game.event_id AND h.game_id IS NULL
      AND (SELECT array_agg(s.entry::int) FROM game_sides s WHERE s.game_id = p_game_id) @> ARRAY[h.bidder, h.other]::int[]) THEN
    RAISE EXCEPTION 'The next match has already started, so this cannot be undone';
  END IF;
  IF v_game.status = 'bye' THEN
    PERFORM retract_side(v_game.winner_game, v_game.winner_side);
    PERFORM retract_side(v_game.loser_game, v_game.loser_side);
    UPDATE games SET status = 'scheduled' WHERE id = p_game_id;
  END IF;
  PERFORM seat_entry(p_game_id, p_side, NULL);
  UPDATE game_sides SET is_empty = false WHERE game_id = p_game_id AND side = p_side;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_table_game(p_event_id uuid, p_number int, p_winner int, p_loser int,
  p_winner_score int DEFAULT NULL, p_loser_score int DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event(p_event_id);
  v_game uuid;
  v_next int;
  v_slot int;
BEGIN
  -- p_number is the game this person expected to be next. Other tables may have
  -- finished since, so only games with these players in them matter.
  IF EXISTS (SELECT 1 FROM games g JOIN game_sides w ON w.game_id = g.id AND w.won AND w.entry = p_winner
             JOIN game_sides l ON l.game_id = g.id AND NOT l.won AND l.entry = p_loser
             WHERE g.event_id = p_event_id AND g.status = 'completed' AND g.position >= p_number
               AND g.recorded_by = auth_profile_id()) THEN RETURN; END IF;
  IF EXISTS (SELECT 1 FROM games g JOIN game_sides s ON s.game_id = g.id AND s.entry IN (p_winner, p_loser)
             WHERE g.event_id = p_event_id AND g.status = 'completed' AND g.position >= p_number) THEN
    RAISE EXCEPTION 'Someone already scored this game';
  END IF;
  v_next := 1 + (SELECT count(*) FROM games WHERE event_id = p_event_id AND status = 'completed');
  v_slot := table_slot(v_event.state, p_winner);
  IF v_event.kind <> 'open_table' OR v_event.status <> 'active' OR v_slot IS NULL OR p_winner = p_loser
    OR v_slot IS DISTINCT FROM table_slot(v_event.state, p_loser) OR p_number IS NULL OR p_number NOT BETWEEN 1 AND v_next THEN
    RAISE EXCEPTION 'The table has changed. Check it and try again';
  END IF;

  PERFORM check_final_score(v_event, p_winner_score, p_loser_score);
  v_game := add_game(p_event_id, v_next);
  PERFORM seat_entry(v_game, 1, (v_event.state -> 'table' ->> (2 * v_slot))::int);
  PERFORM seat_entry(v_game, 2, (v_event.state -> 'table' ->> (2 * v_slot + 1))::int);
  UPDATE game_sides SET won = entry = p_winner, score = CASE WHEN NOT has_final_score(v_event) THEN (entry = p_winner)::int
    WHEN entry = p_winner THEN p_winner_score ELSE p_loser_score END WHERE game_id = v_game;
  UPDATE games SET status = 'completed', completed_at = clock_timestamp(), recorded_by = auth_profile_id(), previous_state = v_event.state
  WHERE id = v_game;
  UPDATE card_hands SET game_id = v_game
  WHERE event_id = p_event_id AND game_id IS NULL AND bidder IN (p_winner, p_loser) AND other IN (p_winner, p_loser);
  -- A game that was dropped halfway, by changing who plays, is not picked up again later
  DELETE FROM card_hands WHERE event_id = p_event_id AND game_id IS NULL
    AND coalesce(table_slot(v_event.state, bidder) <> table_slot(v_event.state, other), true);
  UPDATE events SET state = next_table(p_event_id, v_event.state, p_winner) WHERE id = p_event_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.undo_table_game(p_event_id uuid, p_number int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event(p_event_id);
  v_game games%ROWTYPE;
  v_here int[];
  v_before int[];
  v_rest int[];
  v_table int[];
  v_size int;
BEGIN
  SELECT * INTO v_game FROM games WHERE event_id = p_event_id AND status = 'completed' ORDER BY position DESC LIMIT 1;
  IF v_event.kind <> 'open_table' OR v_game.position IS DISTINCT FROM p_number THEN
    RAISE EXCEPTION 'The table has changed. Check it and try again';
  END IF;
  IF v_event.status <> 'active' OR NOT can_change_result(p_event_id, v_game.recorded_by) THEN
    RAISE EXCEPTION 'This event is over';
  END IF;

  -- Everyone goes back to their own side. Someone who has left since is replaced
  -- by the next in line.
  v_here := ARRAY(SELECT jsonb_array_elements_text((v_event.state -> 'table') || (v_event.state -> 'queue'))::int);
  v_before := ARRAY(SELECT jsonb_array_elements_text(v_game.previous_state -> 'table')::int);
  v_size := jsonb_array_length(v_event.state -> 'table');
  v_rest := ARRAY(SELECT e FROM (
    SELECT DISTINCT ON (e) e, place, n FROM (
      SELECT e, 1 AS place, n FROM unnest(v_before[v_size + 1:]) WITH ORDINALITY u(e, n)
      UNION ALL SELECT e::int, 2, n FROM jsonb_array_elements_text(v_game.previous_state -> 'queue') WITH ORDINALITY u(e, n)
      UNION ALL SELECT e, 3, n FROM unnest(v_here) WITH ORDINALITY u(e, n)
    ) q WHERE e = ANY (v_here) AND NOT e = ANY (v_before[1:v_size]) ORDER BY e, place, n
  ) s ORDER BY place, n);
  FOR i IN 1 .. v_size LOOP
    IF v_before[i] = ANY (v_here) THEN v_table[i] := v_before[i];
    ELSE v_table[i] := v_rest[1]; v_rest := v_rest[2:];
    END IF;
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM card_hands h WHERE h.event_id = p_event_id AND h.game_id IS NULL
      AND table_slot(v_event.state, h.bidder) = table_slot(v_event.state, h.other)
      AND (EXISTS (SELECT 1 FROM game_sides s WHERE s.game_id = v_game.id AND s.entry IN (h.bidder, h.other))
        OR coalesce((array_position(v_table, h.bidder::int) - 1) / 2 <> (array_position(v_table, h.other::int) - 1) / 2, true))
  ) THEN
    RAISE EXCEPTION 'The next game has started. Undo its hands first';
  END IF;
  PERFORM reopen_hands(v_game.id);
  UPDATE games SET status = 'voided' WHERE id = v_game.id;
  UPDATE events SET state = v_event.state || jsonb_build_object('table', to_jsonb(v_table), 'queue', to_jsonb(v_rest))
  WHERE id = p_event_id;
END;
$$;

-- ── Scoring a hand ───────────────────────────────────────────────────────

-- p_number is the hand this person expected to be next. p_bid only matters for
-- a plain bid.
CREATE FUNCTION public.record_hand(p_id uuid, p_event_id uuid, p_number int, p_bidder int, p_other int,
  p_call text, p_bid int, p_taken int, p_tricks int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event(p_event_id);
  v_target int;
  v_game uuid;
  v_bid int := CASE p_call WHEN 'bid' THEN p_bid WHEN 'little' THEN p_tricks WHEN 'big' THEN 2 * p_tricks END;
  v_mine int;
  v_theirs int;
  v_winner int;
  v_loser int;
BEGIN
  IF EXISTS (SELECT 1 FROM card_hands WHERE id = p_id AND event_id = p_event_id) THEN RETURN; END IF;
  SELECT target INTO v_target FROM game_types WHERE id = v_event.game_type_id AND scoring = 'pepper';
  IF v_target IS NULL OR NOT has_final_score(v_event) THEN RAISE EXCEPTION 'This game is not scored by the hand'; END IF;
  IF v_event.status <> 'active' THEN RAISE EXCEPTION 'This event is over'; END IF;
  IF p_bidder IS NULL OR p_other IS NULL OR p_bidder = p_other THEN RAISE EXCEPTION 'Pick who bid'; END IF;

  IF v_event.kind <> 'open_table' THEN
    SELECT g.id INTO v_game FROM games g WHERE g.event_id = p_event_id AND g.status = 'scheduled'
      AND (SELECT array_agg(s.entry::int) FROM game_sides s WHERE s.game_id = g.id) @> ARRAY[p_bidder, p_other];
  END IF;
  IF (CASE WHEN v_event.kind = 'open_table' THEN coalesce(table_slot(v_event.state, p_bidder) <> table_slot(v_event.state, p_other), true)
      ELSE v_game IS NULL END)
    OR p_number IS DISTINCT FROM 1 + (SELECT count(*) FROM card_hands WHERE event_id = p_event_id AND game_id IS NULL
      AND bidder IN (p_bidder, p_other) AND other IN (p_bidder, p_other)) THEN
    RAISE EXCEPTION 'The score has changed. Check it and try again';
  END IF;
  IF p_tricks IS NULL OR p_tricks NOT BETWEEN 1 AND 24 OR p_taken IS NULL OR p_taken NOT BETWEEN 0 AND p_tricks
    OR v_bid IS NULL OR (p_call = 'bid' AND v_bid NOT BETWEEN 1 AND p_tricks) THEN
    RAISE EXCEPTION 'Pick the bid and the tricks';
  END IF;

  INSERT INTO card_hands (id, event_id, number, bidder, other, call, bid, taken, tricks, bidder_points, other_points, recorded_by)
  VALUES (p_id, p_event_id, p_number, p_bidder, p_other, p_call, v_bid, p_taken, p_tricks,
    CASE WHEN p_taken < least(v_bid, p_tricks) THEN -v_bid WHEN p_call = 'big' THEN v_bid ELSE p_taken END,
    p_tricks - p_taken, auth_profile_id());
  -- Counts as using the table, so it does not close by itself
  UPDATE events SET state = state WHERE id = p_event_id;

  v_mine := hands_score(p_event_id, p_bidder, p_other);
  v_theirs := hands_score(p_event_id, p_other, p_bidder);
  IF greatest(v_mine, v_theirs) < v_target OR v_mine = v_theirs THEN RETURN; END IF;
  v_winner := CASE WHEN v_mine > v_theirs THEN p_bidder ELSE p_other END;
  v_loser := CASE WHEN v_mine > v_theirs THEN p_other ELSE p_bidder END;
  IF v_event.kind = 'open_table' THEN
    PERFORM record_table_game(p_event_id, 1 + (SELECT count(*) FROM games WHERE event_id = p_event_id AND status = 'completed')::int,
      v_winner, v_loser, greatest(v_mine, v_theirs), least(v_mine, v_theirs));
  ELSE
    PERFORM record_rack(v_game, 1, (SELECT side FROM game_sides WHERE game_id = v_game AND entry = v_winner)::int,
      greatest(v_mine, v_theirs), least(v_mine, v_theirs));
  END IF;
END;
$$;

-- Takes back the last hand of the game these two are playing.
CREATE FUNCTION public.undo_hand(p_event_id uuid, p_one int, p_two int, p_number int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event(p_event_id);
BEGIN
  IF v_event.status <> 'active' THEN RAISE EXCEPTION 'This event is over'; END IF;
  DELETE FROM card_hands WHERE event_id = p_event_id AND game_id IS NULL AND number = p_number
    AND bidder IN (p_one, p_two) AND other IN (p_one, p_two)
    AND number = (SELECT max(number) FROM card_hands WHERE event_id = p_event_id AND game_id IS NULL
      AND bidder IN (p_one, p_two) AND other IN (p_one, p_two));
  IF NOT FOUND THEN RAISE EXCEPTION 'The score has changed. Check it and try again'; END IF;
  UPDATE events SET state = state WHERE id = p_event_id;
END;
$$;

-- ── Reading ──────────────────────────────────────────────────────────────

CREATE FUNCTION public.hand_row(p_hand public.card_hands)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object('id', p_hand.id, 'number', p_hand.number, 'bidder', p_hand.bidder, 'other', p_hand.other,
    'bid', p_hand.bid, 'call', p_hand.call, 'taken', p_hand.taken, 'tricks', p_hand.tricks,
    'bidder_points', p_hand.bidder_points, 'other_points', p_hand.other_points)
$$;

-- The score sheet of a finished game. Empty when only its final score was entered.
CREATE FUNCTION public.game_hands(p_game_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(jsonb_agg(hand_row(h) ORDER BY h.number), '[]')
  FROM card_hands h JOIN events e ON e.id = h.event_id
  WHERE h.game_id = p_game_id AND place_role(e.place_id) IS NOT NULL
$$;

CREATE OR REPLACE FUNCTION public.event_view(p_event_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'id', e.id, 'place_id', e.place_id, 'kind', e.kind, 'name', e.name, 'game', gt.name, 'sport', gt.sport,
    'play_to', CASE WHEN has_final_score(e) THEN gt.target END,
    'scoring', CASE WHEN has_final_score(e) THEN gt.scoring END,
    'tricks', (SELECT h.tricks FROM card_hands h WHERE h.event_id = e.id ORDER BY h.recorded_at DESC LIMIT 1),
    'hands', (SELECT coalesce(jsonb_agg(hand_row(h) ORDER BY h.number), '[]')
      FROM card_hands h WHERE h.event_id = e.id AND h.game_id IS NULL),
    'mode', e.mode, 'format', e.format, 'target', e.target, 'bracket', e.bracket, 'state', e.state,
    'status', e.status, 'ended_early', e.ended_early, 'created_at', e.created_at, 'completed_at', e.completed_at,
    'can_score', can_score_event(e.id), 'can_manage', can_manage_event(e.id),
    'can_void', place_role(e.place_id) IN ('owner', 'manager'),
    'has_tables', EXISTS (SELECT 1 FROM place_equipment q WHERE q.place_id = e.place_id AND q.sport = gt.sport),
    'tables', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name, 'in_use', table_in_use(q.id)) ORDER BY q.position), '[]')
      FROM event_equipment ee JOIN place_equipment q ON q.id = ee.equipment_id WHERE ee.event_id = e.id),
    'winner', CASE WHEN e.status = 'completed' THEN event_winner(e.id) END,
    'totals', CASE WHEN e.kind = 'team_round_robin' THEN
      (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.team) FROM event_totals(e.id) t) END,
    'entries', (
      SELECT jsonb_agg(jsonb_build_object('entry', t.team,
        'name', CASE WHEN e.kind = 'team_round_robin' THEN 'Team ' || t.team ELSE entry_name(e.id, t.team) END,
        'players', t.players) ORDER BY t.team)
      FROM (SELECT ep.team, jsonb_agg(jsonb_build_object('person', person_of(ep), 'name', player_name(ep),
              -- Team round robin: adds up to the team's points, so without the playoff
              'points', CASE WHEN e.kind = 'team_round_robin' THEN (
                SELECT coalesce(sum(s.points), 0) FROM game_players gp
                JOIN game_sides s ON s.game_id = gp.game_id AND s.side = gp.side
                JOIN games g ON g.id = gp.game_id AND g.status = 'completed' AND NOT g.is_decider
                WHERE gp.event_player_id = ep.id) END) ORDER BY ep.seat) AS players
            FROM event_players ep WHERE ep.event_id = e.id GROUP BY ep.team) t),
    'games', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', g.id, 'position', g.position, 'round', g.round, 'bracket', g.bracket, 'is_decider', g.is_decider,
        'status', g.status, 'completed_at', g.completed_at, 'winner_game', g.winner_game,
        'table_id', CASE WHEN g.status = 'scheduled' THEN g.equipment_id END, 'turn', l.turn,
        'can_change', CASE WHEN g.status = 'completed' THEN can_change_result(e.id, g.recorded_by)
          ELSE can_score_event(e.id) END,
        'racks', (SELECT coalesce(jsonb_agg(r.side ORDER BY r.number), '[]') FROM racks r WHERE r.game_id = g.id),
        'sides', (
          SELECT jsonb_agg(jsonb_build_object('side', s.side, 'entry', s.entry, 'is_empty', s.is_empty, 'score', s.score, 'points', s.points, 'won', s.won,
            'name', CASE WHEN e.kind = 'team_round_robin' THEN
                (SELECT player_name(ep) FROM game_players gp JOIN event_players ep ON ep.id = gp.event_player_id
                 WHERE gp.game_id = s.game_id AND gp.side = s.side)
              ELSE entry_name(e.id, s.entry) END) ORDER BY s.side)
          FROM game_sides s WHERE s.game_id = g.id)
      ) ORDER BY g.is_decider, g.position), '[]')
      FROM games g LEFT JOIN game_line(e.place_id) l ON l.game_id = g.id WHERE g.event_id = e.id AND g.status <> 'voided')
  )
  FROM events e JOIN game_types gt ON gt.id = e.game_type_id
  WHERE e.id = p_event_id
$$;

-- The list counts the hands of a game that is still going
CREATE OR REPLACE FUNCTION public.place_events(p_place_id uuid, p_limit int DEFAULT 20, p_before timestamptz DEFAULT NULL, p_active boolean DEFAULT false)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', e.id, 'kind', e.kind, 'name', e.name, 'game', gt.name, 'rotation', e.state ->> 'rotation', 'status', e.status, 'created_at', e.created_at,
    'format', e.format, 'target', e.target,
    'players', (SELECT count(DISTINCT person_of(ep)) FROM event_players ep WHERE ep.event_id = e.id),
    'winner', CASE WHEN e.status = 'completed' AND event_winner(e.id) IS NOT NULL THEN
      CASE WHEN e.kind = 'team_round_robin' THEN 'Team ' || event_winner(e.id) ELSE entry_name(e.id, event_winner(e.id)) END END,
    'sides', CASE WHEN e.kind = 'match' THEN (
      SELECT jsonb_agg(jsonb_build_object('name', entry_name(e.id, s.entry), 'score', s.score, 'won', s.won) ORDER BY s.side)
      FROM game_sides s JOIN games g ON g.id = s.game_id WHERE g.event_id = e.id)
      WHEN e.state ->> 'rotation' = 'two_teams' THEN (
        SELECT jsonb_agg(jsonb_build_object('name', entry_name(e.id, t), 'won', NULL, 'score', (
          SELECT coalesce(sum(s.score), 0) FROM game_sides s JOIN games g ON g.id = s.game_id
          WHERE g.event_id = e.id AND g.status = 'completed' AND s.entry = t) + hands_score(e.id, t, 3 - t)) ORDER BY t) FROM generate_series(1, 2) t) END
  ) ORDER BY e.created_at DESC), '[]')
  FROM (
    SELECT * FROM events
    WHERE place_id = p_place_id AND place_role(p_place_id) IS NOT NULL AND status <> 'cancelled'
      AND (p_before IS NULL OR created_at < p_before) AND (NOT p_active OR status = 'active')
    ORDER BY created_at DESC LIMIT least(greatest(p_limit, 1), 100)
  ) e JOIN game_types gt ON gt.id = e.game_type_id
$$;

REVOKE EXECUTE ON FUNCTION public.hands_score(uuid, int, int), public.reopen_hands(uuid), public.hand_row(card_hands), public.game_hands(uuid),
  public.record_hand(uuid, uuid, int, int, int, text, int, int, int), public.undo_hand(uuid, int, int, int)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.game_hands(uuid), public.record_hand(uuid, uuid, int, int, int, text, int, int, int), public.undo_hand(uuid, int, int, int)
  TO authenticated;
