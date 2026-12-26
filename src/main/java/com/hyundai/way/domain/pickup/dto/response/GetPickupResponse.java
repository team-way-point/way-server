package com.hyundai.way.domain.pickup.dto.response;

import com.hyundai.way.domain.pickup.domain.Location;
import com.hyundai.way.domain.pickup.domain.PickupStatus;
import com.hyundai.way.domain.pickup.dto.PickupLocationDto;
import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.annotation.Nullable;

public record GetPickupResponse(
        @Schema(description = "현재 픽업 상태입니다. 이동 중은 `MOVING`, 대기 중은 `WAITING`으로 표시합니다.",
                requiredMode = Schema.RequiredMode.REQUIRED, example = "MOVING")
        PickupStatus status,
        @Schema(description = "남은 대기 시간(밀리초)입니다. 이동 중이거나 계산된 대기 시간이 없으면 `null`입니다.",
                requiredMode = Schema.RequiredMode.REQUIRED, types = {"integer", "null"}, format = "int64")
        @Nullable Long remainingWaitMs,
        @Schema(description = "생성 시 입력한 차량 번호입니다. 입력하지 않았으면 `null`입니다.",
                requiredMode = Schema.RequiredMode.REQUIRED, types = {"string", "null"})
        @Nullable String vehicleNumber,
        @Schema(description = "운전자가 확정한 픽업 지점의 주소와 좌표입니다.",
                requiredMode = Schema.RequiredMode.REQUIRED)
        PickupLocationDto pickupLocation,
        @Schema(description = "동승자의 이름과 전화번호입니다.", requiredMode = Schema.RequiredMode.REQUIRED)
        Passenger passenger,
        @Schema(description = "탑승 후 최종 목적지입니다. 생성 시 입력하지 않았으면 `null`입니다.",
                requiredMode = Schema.RequiredMode.REQUIRED, types = {"string", "null"})
        @Nullable String destination
) {
    public static GetPickupResponse from(GetPickupResult result) {
        Location pickupLocation = result.pickupLocation();
        return new GetPickupResponse(
                result.status(),
                result.remainingWaitMs(),
                result.vehicleNumber(),
                new PickupLocationDto(pickupLocation.getAddress(), pickupLocation.getLatitude(), pickupLocation.getLongitude()),
                new Passenger(result.passengerName(), result.passengerPhoneNumber()),
                result.destination());
    }

    @Schema(name = "GetPickupPassenger")
    public record Passenger(
            @Schema(description = "생성 시 입력한 동승자 이름입니다.", requiredMode = Schema.RequiredMode.REQUIRED)
            String name,
            @Schema(description = "동승자 전화번호입니다. 서버 메모리에서 번호를 읽을 수 없으면 `null`입니다.",
                    requiredMode = Schema.RequiredMode.REQUIRED, types = {"string", "null"})
            @Nullable String phoneNumber
    ) {
    }
}
