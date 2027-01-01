-- Pepper: start a game from a score, or correct it on the way. It is a row on
-- the score sheet like a hand, holding the difference, so totals still add up
-- and it can be undone.

ALTER TABLE public.card_hands DROP CONSTRAINT card_hands_call_check;
ALTER TABLE public.card_hands ADD CONSTRAINT card_hands_call_check CHECK (call IN ('bid', 'little', 'big', 'set'));

-- p_number is the row this person expected to be next.
CREATE FUNCTION public.set_hands_score(p_id uuid, p_event_id uuid, p_number int, p_one int, p_two int, p_one_score int, p_two_score int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_event events%ROWTYPE := lock_event(p_event_id);
  v_target int;
  v_one int := p_one_score - hands_score(p_event_id, p_one, p_two);
  v_two int := p_two_score - hands_score(p_event_id, p_two, p_one);
BEGIN
  IF EXISTS (SELECT 1 FROM card_hands WHERE id = p_id AND event_id = p_event_id) THEN RETURN; END IF;
  SELECT target INTO v_target FROM game_types WHERE id = v_event.game_type_id AND scoring = 'pepper';
  IF v_target IS NULL OR NOT has_final_score(v_event) THEN RAISE EXCEPTION 'This game is not scored by the hand'; END IF;
  IF v_event.status <> 'active' THEN RAISE EXCEPTION 'This event is over'; END IF;
  IF p_one IS NULL OR p_two IS NULL OR p_one = p_two
    OR (CASE WHEN v_event.kind = 'open_table' THEN coalesce(table_slot(v_event.state, p_one) <> table_slot(v_event.state, p_two), true)
      ELSE NOT EXISTS (SELECT 1 FROM games g WHERE g.event_id = p_event_id AND g.status = 'scheduled'
        AND (SELECT array_agg(s.entry::int) FROM game_sides s WHERE s.game_id = g.id) @> ARRAY[p_one, p_two]) END)
    OR p_number IS DISTINCT FROM 1 + (SELECT count(*) FROM card_hands WHERE event_id = p_event_id AND game_id IS NULL
      AND bidder IN (p_one, p_two) AND other IN (p_one, p_two)) THEN
    RAISE EXCEPTION 'The score has changed. Check it and try again';
  END IF;
  IF p_one_score IS NULL OR p_two_score IS NULL THEN RAISE EXCEPTION 'Type both scores'; END IF;
  IF least(p_one_score, p_two_score) < -999 OR greatest(p_one_score, p_two_score) > 999 THEN RAISE EXCEPTION 'That score is too large'; END IF;
  IF greatest(p_one_score, p_two_score) >= v_target AND p_one_score <> p_two_score THEN
    RAISE EXCEPTION 'That score ends the game. Use Enter Final Score';
  END IF;
  IF v_one = 0 AND v_two = 0 THEN RAISE EXCEPTION 'That is the score already'; END IF;

  -- tricks is carried over, as the app starts the next hand with the last one's
  INSERT INTO card_hands (id, event_id, number, bidder, other, call, bid, taken, tricks, bidder_points, other_points, recorded_by)
  VALUES (p_id, p_event_id, p_number, p_one, p_two, 'set', 0, 0,
    coalesce((SELECT tricks FROM card_hands WHERE event_id = p_event_id ORDER BY recorded_at DESC LIMIT 1), 6), v_one, v_two, auth_profile_id());
  UPDATE events SET state = state WHERE id = p_event_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_hands_score(uuid, uuid, int, int, int, int, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_hands_score(uuid, uuid, int, int, int, int, int) TO authenticated;
