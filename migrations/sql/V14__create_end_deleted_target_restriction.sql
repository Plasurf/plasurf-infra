-- 영구 삭제한 대상의 활성 제한을 종료한다. 삭제와 같은 트랜잭션에서, 삭제한 뒤 호출한다.
-- 호출자에게 moderation_actions 쓰기 권한을 주지 않도록 소유자 권한으로 실행한다.
-- 종료한 제한이 있으면 true, 활성 제한이 없으면 false를 반환한다.
CREATE FUNCTION end_deleted_target_restriction(p_target_type text, p_target_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_deleted boolean;
    v_ended_at timestamptz := clock_timestamp();
BEGIN
    IF p_target_id IS NULL THEN
        RAISE EXCEPTION 'target id is required' USING ERRCODE = 'invalid_parameter_value';
    END IF;

    CASE p_target_type
        WHEN 'PROFILE' THEN
            -- 삭제한 프로필은 행을 남기고 상태만 바꾼다.
            v_deleted := EXISTS (
                SELECT 1 FROM public.profiles WHERE id = p_target_id AND status = 'DELETED');
        WHEN 'POST' THEN
            v_deleted := NOT EXISTS (
                SELECT 1 FROM public.posts WHERE id = p_target_id);
        WHEN 'REPRESENTATIVE_REVIEW' THEN
            v_deleted := NOT EXISTS (
                SELECT 1 FROM public.profile_places WHERE review_id = p_target_id);
        ELSE
            RAISE EXCEPTION 'unsupported target type: %', p_target_type
                USING ERRCODE = 'invalid_parameter_value';
    END CASE;

    IF NOT v_deleted THEN
        RAISE EXCEPTION 'target is not permanently deleted: % %', p_target_type, p_target_id
            USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;

    UPDATE public.moderation_actions
    SET ended_at = v_ended_at,
        retain_until = v_ended_at + interval '90 days'
    WHERE target_type = p_target_type
        AND target_id = p_target_id
        AND action_type = 'RESTRICT_VISIBILITY'
        AND ended_at IS NULL;

    RETURN FOUND;
END
$$;

-- 실행 권한은 afterMigrate 콜백이 회원 백엔드와 worker에만 준다.
REVOKE ALL ON FUNCTION end_deleted_target_restriction(text, uuid) FROM PUBLIC;

-- 함수가 없던 동안 삭제된 대상에 남은 활성 제한을 정리한다.
-- 실제 삭제 시각을 모두 알 수는 없으므로 보관 기한은 적용 시각부터 계산한다.
UPDATE moderation_actions AS action
SET ended_at = now(),
    retain_until = now() + interval '90 days'
WHERE action.action_type = 'RESTRICT_VISIBILITY'
    AND action.ended_at IS NULL
    AND CASE action.target_type
        WHEN 'PROFILE' THEN EXISTS (
            SELECT 1 FROM profiles WHERE id = action.target_id AND status = 'DELETED')
        WHEN 'POST' THEN NOT EXISTS (
            SELECT 1 FROM posts WHERE id = action.target_id)
        WHEN 'REPRESENTATIVE_REVIEW' THEN NOT EXISTS (
            SELECT 1 FROM profile_places WHERE review_id = action.target_id)
    END;
