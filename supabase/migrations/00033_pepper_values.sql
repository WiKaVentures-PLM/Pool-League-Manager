-- Little pepper is worth 7 and big pepper 14, won or lost. Both need every trick.

UPDATE public.game_types SET rules = 'Play to 42. A team that makes its bid scores the tricks it took, and one that misses loses what it bid. The other team scores its own tricks. Little pepper is a call to take every trick, for 7. Big pepper is the same, for 14.'
WHERE id = 'b3d1c2a8-94e7-4f6d-8a1b-60c9d4be5a22';

CREATE OR REPLACE FUNCTION public.record_hand(p_id uuid, p_event_id uuid, p_number int, p_bidder int, p_other int,
  p_call text, p_bid int, p_taken int, p_tricks int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event(p_event_id);
  v_target int;
  v_game uuid;
  v_bid int := CASE p_call WHEN 'bid' THEN p_bid WHEN 'little' THEN 7 WHEN 'big' THEN 14 END;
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
    CASE WHEN p_taken < (CASE p_call WHEN 'bid' THEN v_bid ELSE p_tricks END) THEN -v_bid WHEN p_call = 'bid' THEN p_taken ELSE v_bid END,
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
