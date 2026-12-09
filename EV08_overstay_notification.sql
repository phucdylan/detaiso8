-- EV08: tạo bản ghi quá thời gian lưu xe sau 5 phút kể từ khi phiên sạc hoàn tất.
-- Chạy bằng quyền quản trị/service_role. Không tự xác nhận xe đã rời trạm.
CREATE OR REPLACE FUNCTION public.create_overstay_after_grace()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status = 'COMPLETED'
     AND OLD.status IS DISTINCT FROM 'COMPLETED'
     AND NEW.ended_at IS NOT NULL THEN
    INSERT INTO public.overstay_records
      (session_id, station_id, overstay_started_at, status)
    VALUES
      (NEW.id, NEW.station_id, NEW.ended_at + INTERVAL '5 minutes', 'ACTIVE')
    ON CONFLICT (session_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_create_overstay_after_grace ON public.charging_sessions;
CREATE TRIGGER trg_create_overstay_after_grace
AFTER UPDATE OF status ON public.charging_sessions
FOR EACH ROW
WHEN (NEW.status = 'COMPLETED' AND OLD.status IS DISTINCT FROM 'COMPLETED')
EXECUTE FUNCTION public.create_overstay_after_grace();

CREATE OR REPLACE FUNCTION public.confirm_overstay_release(p_overstay_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_record public.overstay_records%ROWTYPE;
BEGIN
  IF p_overstay_id IS NULL THEN
    RAISE EXCEPTION 'OVERSTAY_ID_REQUIRED';
  END IF;

  UPDATE public.overstay_records
     SET status = 'RELEASED',
         confirmed_released_at = NOW()
   WHERE id = p_overstay_id
     AND status = 'ACTIVE'
     AND overstay_started_at <= NOW()
  RETURNING * INTO v_record;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'OVERSTAY_NOT_FOUND_OR_GRACE_NOT_FINISHED';
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'overstayId', v_record.id,
    'sessionId', v_record.session_id,
    'stationId', v_record.station_id,
    'status', v_record.status,
    'confirmedReleasedAt', v_record.confirmed_released_at
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_overstay_after_grace() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.confirm_overstay_release(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_overstay_release(uuid) TO service_role;
