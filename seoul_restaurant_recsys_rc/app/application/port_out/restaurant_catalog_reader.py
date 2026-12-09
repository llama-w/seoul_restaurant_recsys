from typing import Protocol

from app.domain.catalog import Catalog


class RestaurantCatalogReader(Protocol):
    def read_all(self) -> Catalog: ...
