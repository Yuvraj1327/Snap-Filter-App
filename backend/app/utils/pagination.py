from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends, Query


@dataclass
class _PageParams:
    page: int = Query(1, ge=1, description="1-based page number")
    page_size: int = Query(20, ge=1, le=100, description="Items per page (max 100)")

    @property
    def offset(self) -> int:
        return (self.page - 1) * self.page_size


PageParams = _PageParams
PageDep = Annotated[_PageParams, Depends()]
