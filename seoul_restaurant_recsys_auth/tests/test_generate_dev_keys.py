import jwt

from scripts.generate_dev_keys import generate_keypair


def test_generates_a_usable_rs256_keypair_in_the_target_directory(tmp_path):
    private_path, public_path = generate_keypair(tmp_path / ".keys")

    token = jwt.encode({"sub": "1"}, private_path.read_text(), algorithm="RS256")
    assert jwt.decode(token, public_path.read_text(), algorithms=["RS256"]) == {
        "sub": "1"
    }
