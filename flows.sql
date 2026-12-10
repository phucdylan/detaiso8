-- EV08 Overstay policy migration (review before applying)
-- Policy basis chosen for this project: 10-minute grace; tiered per-minute fee; cap 1,000,000 VND.
-- This does NOT charge a payment method. It records the fee on overstay_records.

ALTER TABLE public.overstay_records
  ADD COLUMN IF NOT EXISTS penalty_minutes integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS penalty_amount numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS fee_currency text NOT NULL DEFAULT 'VND',
  ADD COLUMN IF NOT EXISTS fee_policy_version text NOT NULL DEFAULT 'VGREEN_REFERENCE_2025_11';

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='overstay_records_penalty_minutes_nonnegative') THEN
    ALTER TABLE public.overstay_records ADD CONSTRAINT overstay_records_penalty_minutes_nonnegative CHECK (penalty_minutes >= 0);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='overstay_records_penalty_amount_nonnegative') THEN
    ALTER TABLE public.overstay_records ADD CONSTRAINT overstay_records_penalty_amount_nonnegative CHECK (penalty_amount >= 0);
  END IF;
END $$;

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
      (NEW.id, NEW.station_id, NEW.ended_at + INTERVAL '10 minutes', 'ACTIVE')
    ON CONFLICT (session_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_overstay()
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'overstayId', o.id,
        'status', o.status,
        'graceEndsAt', o.overstay_started_at,
        'confirmedReleasedAt', o.confirmed_released_at,
        'sessionId', cs.id,
        'sessionCode', cs.session_code,
        'sessionStartedAt', cs.started_at,
        'chargeCompletedAt', cs.ended_at,
        'stationId', s.id,
        'stationCode', s.station_code,
        'stationName', s.name,
        'vehicleId', v.id,
        'licensePlate', v.license_plate,
        'vehicleName', COALESCE(v.vehicle_name, concat_ws(' ', v.brand, v.model)),
        'customerName', COALESCE(up.full_name, up.display_name),
        'customerPhone', up.phone,
        'remainingSeconds', GREATEST(0, CEIL(EXTRACT(EPOCH FROM (o.overstay_started_at - NOW())))::integer),
        'overdueMinutes', GREATEST(0, CEIL(EXTRACT(EPOCH FROM (NOW() - o.overstay_started_at)) / 60)::integer),
        'penaltyMinutes', CASE WHEN o.status='RELEASED' THEN o.penalty_minutes ELSE GREATEST(0, CEIL(EXTRACT(EPOCH FROM (NOW() - o.overstay_started_at)) / 60)::integer) END,
        'penaltyAmount', CASE WHEN o.status='RELEASED' THEN o.penalty_amount ELSE LEAST(1000000::numeric,
          LEAST(GREATEST(0, CEIL(EXTRACT(EPOCH FROM (NOW() - o.overstay_started_at)) / 60)::integer),50)*1000
          + LEAST(GREATEST(0, CEIL(EXTRACT(EPOCH FROM (NOW() - o.overstay_started_at)) / 60)::integer-50),60)*2000
          + GREATEST(0, CEIL(EXTRACT(EPOCH FROM (NOW() - o.overstay_started_at)) / 60)::integer-110)*4000) END,
        'feeCurrency', o.fee_currency,
        'feePolicyVersion', o.fee_policy_version
      ) ORDER BY o.overstay_started_at ASC
    ), '[]'::jsonb
  )
  FROM public.overstay_records o
  JOIN public.charging_sessions cs ON cs.id = o.session_id
  JOIN public.stations s ON s.id = o.station_id
  LEFT JOIN public.vehicles v ON v.id = cs.vehicle_id
  LEFT JOIN public.user_profiles up ON up.user_id = cs.user_id
  WHERE o.status = 'ACTIVE'
     OR (o.status = 'RELEASED' AND o.confirmed_released_at >= NOW() - INTERVAL '30 days');
$function$;

CREATE OR REPLACE FUNCTION public.confirm_overstay_release(p_overstay_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_record public.overstay_records%ROWTYPE;
  v_minutes integer;
  v_fee numeric(12,2);
BEGIN
  IF p_overstay_id IS NULL THEN RAISE EXCEPTION 'OVERSTAY_ID_REQUIRED'; END IF;

  SELECT * INTO v_record
  FROM public.overstay_records
  WHERE id=p_overstay_id AND status='ACTIVE'
  FOR UPDATE;

  IF NOT FOUND OR v_record.overstay_started_at > NOW() THEN
    RAISE EXCEPTION 'OVERSTAY_NOT_FOUND_OR_GRACE_NOT_FINISHED';
  END IF;

  v_minutes := GREATEST(0, CEIL(EXTRACT(EPOCH FROM (NOW()-v_record.overstay_started_at))/60)::integer);
  v_fee := LEAST(1000000::numeric,
    LEAST(v_minutes,50)*1000
    + LEAST(GREATEST(v_minutes-50,0),60)*2000
    + GREATEST(v_minutes-110,0)*4000);

  UPDATE public.overstay_records
     SET status='RELEASED', confirmed_released_at=NOW(),
         penalty_minutes=v_minutes, penalty_amount=v_fee,
         fee_currency='VND', fee_policy_version='VGREEN_REFERENCE_2025_11'
   WHERE id=p_overstay_id
  RETURNING * INTO v_record;

  RETURN jsonb_build_object(
    'ok',true,'overstayId',v_record.id,'sessionId',v_record.session_id,
    'stationId',v_record.station_id,'status',v_record.status,
    'confirmedReleasedAt',v_record.confirmed_released_at,
    'penaltyMinutes',v_record.penalty_minutes,'penaltyAmount',v_record.penalty_amount,
    'feeCurrency',v_record.fee_currency,'feePolicyVersion',v_record.fee_policy_version
  );
END;
$function$;

-- Keep privileged RPCs unavailable to browser roles.
REVOKE ALL ON FUNCTION public.admin_list_overstay() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_overstay() TO service_role;
REVOKE ALL ON FUNCTION public.confirm_overstay_release(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_overstay_release(uuid) TO service_role;
