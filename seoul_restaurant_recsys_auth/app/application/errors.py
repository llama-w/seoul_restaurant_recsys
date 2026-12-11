class EmailTakenError(Exception):
    pass


class InvalidCredentialsError(Exception):
    pass


class InvalidRefreshTokenError(Exception):
    pass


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
