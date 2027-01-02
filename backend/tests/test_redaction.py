from gateway.redaction import Redactor


def test_redacts_email_phone_pan_aadhaar_and_card():
    text = (
        "Mail a@b.com, PAN ABCDE1234F, Aadhaar 2345 6789 0123, "
        "card 4111 1111 1111 1111, call +91 98765 43210 or 9876543210."
    )
    result = Redactor().redact(text)
    for raw in [
        "a@b.com",
        "ABCDE1234F",
        "2345 6789 0123",
        "4111 1111 1111 1111",
        "+91 98765 43210",
        "9876543210",
    ]:
        assert raw not in result.text, raw
    for placeholder in ["<<EMAIL_1>>", "<<PAN_1>>", "<<AADHAAR_1>>", "<<CARD_1>>", "<<PHONE_1>>"]:
        assert placeholder in result.text, placeholder
    assert result.rehydrate(result.text) == text


def test_non_luhn_card_candidate_left_alone():
    text = "order 1234 5678 9012 total"
    result = Redactor().redact(text)
    assert result.text == text


def test_repeated_value_reuses_placeholder():
    result = Redactor().redact("a@b.com and a@b.com")
    assert result.text == "<<EMAIL_1>> and <<EMAIL_1>>"
    assert result.rehydrate(result.text) == "a@b.com and a@b.com"
