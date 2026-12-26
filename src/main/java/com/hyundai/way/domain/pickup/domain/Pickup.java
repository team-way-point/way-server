package com.hyundai.way.domain.pickup.domain;

import com.hyundai.way.domain.driver.domain.DriverAccount;
import com.hyundai.way.domain.invitation.domain.Invitation;
import com.hyundai.way.global.entity.BaseEntity;
import jakarta.persistence.CascadeType;
import jakarta.persistence.Column;
import jakarta.persistence.Embedded;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.OneToOne;
import jakarta.persistence.Table;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;
import java.util.Objects;

@Table(name = "pickup")
@Entity
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class Pickup extends BaseEntity {

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "pickup_id")
    private Long id;

    @Column(name = "request_id", nullable = false)
    private String requestId;

    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.VARCHAR)
    @Column(name = "pickup_status", nullable = false, length = 20)
    private PickupStatus status;

    @Column(name = "vehicle_number")
    private String vehicleNumber;

    @Column(name = "passenger_name", nullable = false)
    private String passengerName;

    @Embedded
    private Location pickupLocation;

    @Column(name = "destination_address")
    private String destination;

    @Column(name = "waiting_ends_at")
    private Instant waitingEndsAt;

    @OneToOne(mappedBy = "pickup", cascade = CascadeType.PERSIST)
    private Invitation invitation;

    @OneToOne(mappedBy = "pickup", cascade = CascadeType.PERSIST)
    private Completion completion;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "driver_account_id")
    private DriverAccount driverAccount;

    //=== Constructor ===
    @Builder(access = AccessLevel.PRIVATE)
    private Pickup(String requestId, PickupStatus status, String vehicleNumber, String passengerName,
                   Location pickupLocation, String destination, Instant waitingEndsAt) {
        this.requestId = requestId;
        this.status = status;
        this.vehicleNumber = vehicleNumber;
        this.passengerName = passengerName;
        this.pickupLocation = pickupLocation;
        this.destination = destination;
        this.waitingEndsAt = waitingEndsAt;
    }

    public static Pickup create(
            String requestId, String vehicleNumber, String passengerName, Location pickupLocation,
            String destination, DriverAccount driverAccount) {
        Pickup pickup = Pickup.builder()
                .requestId(requestId)
                .status(PickupStatus.MOVING)
                .vehicleNumber(normalizeBlankToNull(vehicleNumber))
                .passengerName(passengerName)
                .pickupLocation(pickupLocation)
                .destination(destination)
                .waitingEndsAt(null)
                .build();
        pickup.connectWithDriverAccount(driverAccount);
        return pickup;
    }

    private static String normalizeBlankToNull(String vehicleNumber) {
        return vehicleNumber == null || vehicleNumber.isBlank() ? null : vehicleNumber;
    }

    //=== Util Method ==

    public void connectWithInvitation(Invitation invitation) {
        Objects.requireNonNull(invitation, "invitation is not null");
        this.invitation = invitation;
    }

    public void connectWithCompletion(Completion completion) {
        Objects.requireNonNull(completion, "completion is not null");
        this.completion = completion;
    }

    public void connectWithDriverAccount(DriverAccount driverAccount) {
        Objects.requireNonNull(driverAccount, "DriverAccount is not null");
        this.driverAccount = driverAccount;
        this.driverAccount.getPickups().add(this);
    }

    //=== Domain Polish ===

    //TODO: waitingEndsAt 추가 메서드 제작

    public Long resolveRemainingWaitMs(Instant now) {
        return switch (this.status) {
            case WAITING -> calculateWaitTimeLeft(now);
            case MOVING -> null;
        };
    }

    public boolean isCompleted() {
        return this.completion != null;
    }

    private Long calculateWaitTimeLeft(Instant now) {
        //TODO: 남은 시간 계산하는 도메인 로직 작성
        return null;
    }
}
