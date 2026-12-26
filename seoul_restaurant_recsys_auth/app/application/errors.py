class EmailTakenError(Exception):
    pass


class InvalidCredentialsError(Exception):
    pass


class InvalidRefreshTokenError(Exception):
    pass


class UserNotFoundError(Exception):
    """토큰을 저장하려는 사이에 그 유저가 탈퇴했다."""


class KakaoNotConfiguredError(Exception):
    pass


class InvalidChallengeError(Exception):
    pass


class InvalidKakaoStateError(Exception):
    pass


class InvalidKakaoCodeError(Exception):
    pass


class KakaoLoginFailedError(Exception):
    """카카오 오류·타임아웃·이상한 응답. 메시지에 code·토큰 같은 원문을 넣지 않는다."""


class NicknameTakenError(Exception):
    pass


class AuthRequiredError(Exception):
    """gateway 가 넣는 X-User-Id 가 없거나 올바르지 않거나, 그 유저가 없다."""


class AppleUnavailableError(Exception):
    """Apple 장애·타임아웃·설정 없음. 메시지에 code·토큰·client_secret 원문을 넣지 않는다."""


class AppleReauthRequiredError(Exception):
    """Apple 유저가 authorizationCode 없이 탈퇴를 불렀다."""


class InvalidAppleCodeError(Exception):
    """Apple 이 authorizationCode 를 거절했다 (invalid_grant)."""
