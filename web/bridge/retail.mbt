///|
/// Match the browser's existing Unicode catalog keys. This host operation
/// stays in the web adapter, outside the portable retail package.
#cfg(target="js")
extern "js" fn browser_lower(value : String) -> String =
  #| value => value.toLowerCase()

///|
#cfg(not(target="js"))
fn browser_lower(value : String) -> String {
  value.to_lower()
}

///|
#derive(FromJson)
priv struct BrowserRow {
  template : String
  order : Json
  memberId : String?
  changes : Array[@retail.StockChange]?
  day : String?
}

///|
#derive(FromJson)
priv struct StockRequest {
  products : Json
  row : BrowserRow
}

///|
#derive(FromJson)
priv struct SearchRequest {
  products : Json
  query : String
}

///|
#derive(FromJson)
priv struct ScanRequest {
  products : Json
  code : String
}

///|
#derive(FromJson)
priv struct CsvRequest {
  timestamp : String
  rows : Array[@retail.CsvRow]
}

///|
fn encode_browser_product(product : @retail.Product) -> Json {
  let j = @json.ToJson::to_json(product)
  if j is Object(fields) && !fields.contains("stock") {
    fields["stock"] = Json::null()
  }
  j
}

///|
fn BrowserRow::trade(self : BrowserRow) -> @retail.Trade raise {
  match self.template {
    "sale" => Sale(@json.from_json(self.order))
    "return" => Refund(@json.from_json(self.order))
    _ => raise @retail.InvalidRecord("无效的成交类型")
  }
}

///|
// Browser v1 persists an untracked product as "stock":null. The derived
// MoonBit decoder represents None by an absent field. Adapt the parsed copy.
fn decode_catalog(input : Json) -> Array[@retail.Product] raise {
  if input is Array(rows) {
    for row in rows {
      if row is Object(fields) && fields.get("stock") is Some(Null) {
        fields.remove("stock")
      }
    }
  }
  @json.from_json(input)
}

///|
fn retail_request(operation : String, input : Json) -> Json raise {
  match operation {
    "catalog" | "saveProduct" => {
      let products = decode_catalog(input)
      if operation == "saveProduct" &&
        products.last() is Some(p) &&
        @retail.is_manual_sku(browser_lower(p.sku)) {
        raise @retail.InvalidRecord(
          "此编号保留给手工录入的商品，请更换商品编号",
        )
      }
      @retail.validate_catalog(products, fold=browser_lower)
      Json::null()
    }
    "members" => {
      @retail.validate_members(@json.from_json(input), fold=browser_lower)
      Json::null()
    }
    "stock" => {
      let request : StockRequest = @json.from_json(input)
      @json.ToJson::to_json(
        @retail.plan_stock(
          decode_catalog(request.products),
          request.row.trade(),
          fold=browser_lower,
        ),
      )
    }
    "canPrint" => {
      let (template, paper, order) : (String, String, Json) = @json.from_json(
        input,
      )
      Json::boolean(
        compile_order(template, paper, order.stringify(), false, false) is Ok(_),
      )
    }
    "priceReturn" => {
      let (sale, prior, items) : (
        @escpos.ApparelOrder,
        Array[@escpos.ApparelItem],
        Array[@escpos.ApparelItem],
      ) = @json.from_json(input)
      @json.ToJson::to_json(
        @retail.plan_refund_items(sale, prior, items, fold=browser_lower),
      )
    }
    "ledger" | "refundAudit" => {
      let rows : Array[BrowserRow] = @json.from_json(input)
      let events : Array[@retail.Posting] = []
      for row in rows {
        guard row.memberId is Some(member_id) && row.changes is Some(changes) else {
          raise @retail.InvalidRecord(
            "成交流水缺少会员编号或库存记录",
          )
        }
        events.push({ trade: row.trade(), member_id, changes, })
      }
      if operation == "refundAudit" {
        return @json.ToJson::to_json(
          @retail.audit_refunds(events, fold=browser_lower),
        )
      }
      @retail.validate_ledger(events, fold=browser_lower)
      Json::null()
    }
    "report" => {
      let rows : Array[BrowserRow] = @json.from_json(input)
      let records = []
      for row in rows {
        guard row.day is Some(day) else {
          raise @retail.InvalidRecord("缺少本地营业日期")
        }
        records.push((day, row.trade()))
      }
      @json.ToJson::to_json(@retail.sales_report(records, fold=browser_lower))
    }
    "amounts" => {
      let row : BrowserRow = @json.from_json(input)
      @json.ToJson::to_json(row.trade().amounts())
    }
    "search" => {
      let req : SearchRequest = @json.from_json(input)
      let found = @retail.search_products(
        decode_catalog(req.products),
        req.query,
        fold=browser_lower,
      )
      Json::array(found.map(encode_browser_product))
    }
    "scan" => {
      let req : ScanRequest = @json.from_json(input)
      match
        @retail.scan_product(
          decode_catalog(req.products),
          req.code,
          fold=browser_lower,
        ) {
        NotFound =>
          raise @retail.InvalidRecord(
            "未找到该条码或编号，请核对商品库",
          )
        Ambiguous =>
          raise @retail.InvalidRecord(
            "条码和编号对应不同商品，请使用「从库选品」",
          )
        Matched(p) => encode_browser_product(p)
      }
    }
    "csv" => {
      let req : CsvRequest = @json.from_json(input)
      Json::string(
        @retail.format_reconcile_csv(req.rows, timestamp_header=req.timestamp),
      )
    }
    _ => raise @retail.InvalidRecord("不支持的门店操作")
  }
}

///|
/// JSON boundary for the static site. Domain failures are safe to show in the UI.
#export_name("retail")
pub fn retail(operation : String, raw : String) -> String {
  retail_request(operation, @escpos.parse_integer_json(raw)).stringify() catch {
    @retail.InvalidRecord(message) => failure(message)
    _ =>
      failure(
        "门店数据格式错误，请检查商品、会员和订单字段",
      )
  }
}
