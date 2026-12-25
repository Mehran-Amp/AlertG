from fastapi.testclient import TestClient
from server import app


def test_app_version_endpoint_defaults(monkeypatch):
    for key in (
        "APP_ANDROID_PACKAGE_ID",
        "APP_SHARE_URL",
        "APP_RELEASE_VERSION",
        "APP_RELEASE_BUILD",
        "APP_MIN_REQUIRED_BUILD",
        "APP_RELEASE_BUILD_CAFEBAZAAR",
        "APP_RELEASE_BUILD_MYKET",
        "APP_RELEASE_BUILD_GOOGLEPLAY",
        "APP_RELEASE_BUILD_APPSTORE",
        "APP_STORE_URL_APPSTORE",
        "APP_UPDATE_NOTES_FA",
        "APP_UPDATE_NOTES_EN",
    ):
        monkeypatch.delenv(key, raising=False)

    client = TestClient(app)
    res = client.get("/api/app-version")
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "ok"
    assert data["package_id"] == "com.faridamp.anipricealert"
    stores = data["stores"]
    assert set(stores.keys()) == {
        "googleplay",
        "cafebazaar",
        "myket",
        "appstore",
        "direct",
    }
    assert stores["cafebazaar"]["deep_link_url"] == "bazaar://details?id=com.faridamp.anipricealert"
    assert stores["cafebazaar"]["store_url"] == "https://cafebazaar.ir/app/com.faridamp.anipricealert"
    assert stores["myket"]["deep_link_url"] == "myket://details?id=com.faridamp.anipricealert"
    assert stores["myket"]["store_url"] == "https://myket.ir/app/com.faridamp.anipricealert"
    assert stores["googleplay"]["deep_link_url"] == "market://details?id=com.faridamp.anipricealert"
    assert stores["googleplay"]["store_url"] == "https://play.google.com/store/apps/details?id=com.faridamp.anipricealert"
    assert stores["cafebazaar"]["latest_build"] == 0


def test_app_version_endpoint_per_store_overrides(monkeypatch):
    monkeypatch.setenv("APP_RELEASE_VERSION", "3.8.0")
    monkeypatch.setenv("APP_RELEASE_BUILD", "36")
    monkeypatch.setenv("APP_MIN_REQUIRED_BUILD", "35")
    monkeypatch.setenv("APP_RELEASE_BUILD_CAFEBAZAAR", "37")
    monkeypatch.setenv("APP_RELEASE_BUILD_GOOGLEPLAY", "35")
    monkeypatch.setenv("APP_STORE_URL_APPSTORE", "https://apps.apple.com/app/id123456789")
    monkeypatch.setenv("APP_SHARE_URL", "https://aegkala.com/anipricealert")
    monkeypatch.setenv("APP_UPDATE_NOTES_FA", "بهبود سرعت رادار و رفع باگ‌ها")
    monkeypatch.setenv("APP_UPDATE_NOTES_EN", "Faster radar & bug fixes")

    client = TestClient(app)
    res = client.get("/api/app-version")
    assert res.status_code == 200
    data = res.json()
    assert data["share_url"] == "https://aegkala.com/anipricealert"
    assert data["release_notes"]["fa"] == "بهبود سرعت رادار و رفع باگ‌ها"
    assert data["release_notes"]["en"] == "Faster radar & bug fixes"

    stores = data["stores"]
    # Cafe Bazaar approved build 37 early
    assert stores["cafebazaar"]["latest_build"] == 37
    assert stores["cafebazaar"]["min_required_build"] == 35
    # Google Play is still on build 35
    assert stores["googleplay"]["latest_build"] == 35
    # Myket inherits global default build 36
    assert stores["myket"]["latest_build"] == 36
    # App Store uses custom iOS URL
    assert stores["appstore"]["store_url"] == "https://apps.apple.com/app/id123456789"


def test_app_version_announcement_missing_or_disabled(monkeypatch, tmp_path):
    missing = tmp_path / "does_not_exist.json"
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(missing))
    client = TestClient(app)
    res = client.get("/api/app-version")
    assert res.status_code == 200
    assert res.json()["announcement"] is None

    import json
    disabled = tmp_path / "disabled.json"
    disabled.write_text(
        json.dumps(
            {
                "enabled": False,
                "id": "ann_disabled",
                "title": {"fa": "تست", "en": "Test"},
                "body": {"fa": "متن", "en": "Body"},
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(disabled))
    assert client.get("/api/app-version").json()["announcement"] is None


def test_app_version_announcement_valid_sanitized_and_url_filtering(monkeypatch, tmp_path):
    import json
    from datetime import datetime, timedelta, timezone

    future_iso = (datetime.now(timezone.utc) + timedelta(days=2)).isoformat()
    ann_file = tmp_path / "announcement.json"
    ann_file.write_text(
        json.dumps(
            {
                "enabled": True,
                "id": "launch_notice_001",
                "severity": "promo",
                "title": {"fa": "اطلاعیه جدید", "en": "New Notice"},
                "body": {"fa": "جزئیات این اطلاعیه", "en": "Details here"},
                "action_url": "https://aegkala.com/news",
                "action_label": {"fa": "مشاهده", "en": "View"},
                "expires_at": future_iso,
                "languages": ["fa", "en"],
                "unexpected_extra": "should_not_leak",
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(ann_file))
    client = TestClient(app)
    data = client.get("/api/app-version").json()["announcement"]
    assert data is not None
    assert data["id"] == "launch_notice_001"
    assert data["severity"] == "promo"
    assert data["title"]["fa"] == "اطلاعیه جدید"
    assert data["action_url"] == "https://aegkala.com/news"
    assert data["action_label"]["fa"] == "مشاهده"
    assert data["languages"] == ["fa", "en"]
    assert "unexpected_extra" not in data

    # Valid Telegram deep link is preserved
    ann_file.write_text(
        json.dumps(
            {
                "enabled": True,
                "id": "tg_notice_002",
                "title": {"fa": "کانال تلگرام"},
                "action_url": "tg://resolve?domain=ANIPriceAlert_bot",
                "action_label": {"fa": "عضویت"},
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    tg_data = client.get("/api/app-version").json()["announcement"]
    assert tg_data is not None
    assert tg_data["action_url"] == "tg://resolve?domain=ANIPriceAlert_bot"

    # Unsafe schemes are stripped along with action_label
    for bad_url in (
        "javascript:alert(1)",
        "data:text/html,<script>alert(1)</script>",
        "file:///etc/passwd",
        "https://",
    ):
        ann_file.write_text(
            json.dumps(
                {
                    "enabled": True,
                    "id": "bad_url_003",
                    "title": {"en": "Safe Title"},
                    "action_url": bad_url,
                    "action_label": {"en": "Open"},
                }
            ),
            encoding="utf-8",
        )
        sanitized = client.get("/api/app-version").json()["announcement"]
        assert sanitized is not None
        assert sanitized["action_url"] == ""
        assert sanitized["action_label"] == {}


def test_app_version_announcement_expired_invalid_and_oversized(monkeypatch, tmp_path):
    import json
    from datetime import datetime, timedelta, timezone

    client = TestClient(app)

    # Expired
    past_iso = (datetime.now(timezone.utc) - timedelta(hours=1)).isoformat()
    expired = tmp_path / "expired.json"
    expired.write_text(
        json.dumps(
            {
                "enabled": True,
                "id": "old_001",
                "title": {"en": "Expired"},
                "expires_at": past_iso,
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(expired))
    assert client.get("/api/app-version").json()["announcement"] is None

    # Invalid ID
    bad_id = tmp_path / "bad_id.json"
    bad_id.write_text(
        json.dumps({"enabled": True, "id": "../bad id", "title": {"en": "Hello"}}),
        encoding="utf-8",
    )
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(bad_id))
    assert client.get("/api/app-version").json()["announcement"] is None

    # Malformed JSON
    broken = tmp_path / "broken.json"
    broken.write_text("{not-valid-json", encoding="utf-8")
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(broken))
    assert client.get("/api/app-version").json()["announcement"] is None

    # Oversized (> 64 KB)
    oversized = tmp_path / "oversized.json"
    oversized.write_text(" " * 70000 + "{}", encoding="utf-8")
    monkeypatch.setenv("APP_ANNOUNCEMENT_FILE", str(oversized))
    assert client.get("/api/app-version").json()["announcement"] is None

