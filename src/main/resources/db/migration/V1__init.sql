-- 적용한 뒤에는 이 파일을 고치지 않는다. 변경은 V2 이후 파일로 추가한다.

CREATE TABLE driver_account (
    driver_account_id BIGINT       NOT NULL AUTO_INCREMENT,
    token_hash        VARCHAR(255) NOT NULL,
    is_revoked        BIT(1)       NOT NULL,
    expires_at        VARCHAR(255) NOT NULL,
    created_at        DATETIME(6),
    updated_at        DATETIME(6),
    PRIMARY KEY (driver_account_id)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE pickup (
    pickup_id           BIGINT       NOT NULL AUTO_INCREMENT,
    driver_account_id   BIGINT,
    request_id          VARCHAR(255) NOT NULL,
    pickup_status       VARCHAR(20)  NOT NULL,
    vehicle_number      VARCHAR(255),
    passenger_name      VARCHAR(255) NOT NULL,
    pickup_address      VARCHAR(255) NOT NULL,
    pickup_latitude     DOUBLE       NOT NULL,
    pickup_longitude    DOUBLE       NOT NULL,
    destination_address VARCHAR(255),
    waiting_ends_at     DATETIME(6),
    created_at          DATETIME(6),
    updated_at          DATETIME(6),
    PRIMARY KEY (pickup_id),
    KEY idx_pickup_driver_account (driver_account_id),
    CONSTRAINT fk_pickup_driver_account
        FOREIGN KEY (driver_account_id) REFERENCES driver_account (driver_account_id),
    CONSTRAINT ck_pickup_status
        CHECK (pickup_status IN ('MOVING', 'WAITING'))
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE invitation (
    pickup_id       BIGINT       NOT NULL,
    code_lookup_key VARCHAR(255) NOT NULL,
    code_expires_at DATETIME(6)  NOT NULL,
    code_consumed   BIT(1)       NOT NULL,
    created_at      DATETIME(6),
    updated_at      DATETIME(6),
    PRIMARY KEY (pickup_id),
    CONSTRAINT uk_invitation_code_lookup_key UNIQUE (code_lookup_key),
    CONSTRAINT fk_invitation_pickup
        FOREIGN KEY (pickup_id) REFERENCES pickup (pickup_id)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE completion (
    pickup_id  BIGINT NOT NULL,
    created_at DATETIME(6),
    updated_at DATETIME(6),
    PRIMARY KEY (pickup_id),
    CONSTRAINT fk_completion_pickup
        FOREIGN KEY (pickup_id) REFERENCES pickup (pickup_id)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_0900_ai_ci;
