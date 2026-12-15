from semas.guard import exceeds_mass_deactivation


def test_deactivating_more_than_20_percent_of_previously_active_exceeds():
    assert exceeds_mass_deactivation(deactivated=21, previously_active=100)


def test_deactivating_exactly_20_percent_is_allowed():
    assert not exceeds_mass_deactivation(deactivated=20, previously_active=100)


def test_first_load_with_nothing_active_never_exceeds():
    assert not exceeds_mass_deactivation(deactivated=0, previously_active=0)
