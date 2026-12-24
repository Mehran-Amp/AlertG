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
