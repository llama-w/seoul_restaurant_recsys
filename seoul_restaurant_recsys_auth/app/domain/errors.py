class InvalidEmailError(ValueError):
    pass


class InvalidPasswordError(ValueError):
    pass


class InvalidNicknameError(ValueError):
    pass


class InvalidAppleTokenError(ValueError):
    """identityToken 의 서명·클레임이 틀렸다. 메시지에 토큰 원문을 넣지 않는다."""
