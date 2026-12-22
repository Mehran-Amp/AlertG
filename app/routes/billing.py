"""FastAPI routes for CafeBazaar In-App Billing receipt verification & entitlements.

NOTE: `server.py` is PR-gated and has NOT been modified yet. Once approved by the owner,
register this router with:
    from app.routes import billing as billing_routes
    app.include_router(billing_routes.router)
"""

from __future__ import annotations

import asyncio
from typing import Any, Dict, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from app.billing_cafebazaar import (
    BillingError,
    check_verify_rate_limit,
    get_entitlement,
    verify_and_record_purchase,
)
from app.plans_config import (
    PlanConfigError,
    get_plans_config,
    update_plans_config,
)
from app.security import ADMIN_DEP, API_DEP, require_session

try:
    from starlette.concurrency import run_in_threadpool
except ImportError:
    async def run_in_threadpool(func, *args, **kwargs):
        return await asyncio.to_thread(func, *args, **kwargs)

router = APIRouter()


class BillingVerifyRequest(BaseModel):
    store: str = Field(..., min_length=1, max_length=32)
    sku_id: str = Field(..., min_length=1, max_length=64)
    purchase_token: str = Field(..., min_length=1, max_length=1024)
    order_id: Optional[str] = Field(None, max_length=128)
    product_type: Optional[str] = Field(None, max_length=32)


class PlansUpdateRequest(BaseModel):
    plans: Dict[str, Dict[str, Any]]


@router.get("/api/billing/plans", dependencies=API_DEP)
async def get_billing_plans() -> Dict[str, Any]:
    """Returns the active server-configured plan limits and feature flags."""
    return await run_in_threadpool(get_plans_config)


@router.put("/api/billing/plans", dependencies=ADMIN_DEP)
async def put_billing_plans(body: PlansUpdateRequest) -> Dict[str, Any]:
    """Admin-only partial update of plan limits/features persisted atomically to plans_config.json."""
    try:
        return await run_in_threadpool(update_plans_config, body.plans)
    except PlanConfigError as exc:
        raise HTTPException(
            status_code=400,
            detail={"status": exc.code, "message": exc.message},
        )


@router.post("/api/billing/verify", dependencies=API_DEP)
async def post_billing_verify(
    body: BillingVerifyRequest,
    acct_id: str = Depends(require_session),
) -> Dict[str, Any]:
    """Verifies a store purchase token server-side and records entitlement for the signed-in account."""
    try:
        check_verify_rate_limit(acct_id)
        result = await run_in_threadpool(
            verify_and_record_purchase,
            acct_id=acct_id,
            store=body.store,
            sku_id=body.sku_id,
            purchase_token=body.purchase_token,
            order_id=body.order_id,
            product_type=body.product_type,
        )
        return result.to_dict()
    except BillingError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail={"status": exc.code, "message": exc.message},
        )


@router.get("/api/billing/entitlement", dependencies=API_DEP)
async def get_billing_entitlement(
    acct_id: str = Depends(require_session),
) -> Dict[str, Any]:
    """Returns the verified effective subscription entitlement for the signed-in account."""
    return await run_in_threadpool(get_entitlement, acct_id)
