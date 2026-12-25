-- 모든 레이블은 타입 하나를 가진다. 타입이 없는 기존 레이블이 있으면 실패하므로 먼저 지정한다.
ALTER TABLE place_labels
    ALTER COLUMN type SET NOT NULL;
