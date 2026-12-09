// NpdRfqStatusService: Service layer for the SAP NPD RFQ status CPI endpoint (ZGBSDFM_SFDC_RFQ_STATUS).
// Strictly SAP -> Salesforce: the request carries search keys only (RFQ_ID, SALES_ORG, DIVISION);
// status, dates and stage are never sent to SAP. The call is synchronous (JSON POST through CPI) and
// must never be made from trigger context. Used by NpdRfqStatusController (on-open display) and
// NpdRfqStatusBatch (daily stage sync). Does no DML on business data (failures go to Error_Log__c).
// Status fields in the response carry the status text (CPI maps the SAP code); there are no *_TXT fields.
public with sharing class NpdRfqStatusService {
  // Endpoint developer name in API_Endpoint__mdt (Endpoint_URL__c = http/SFDC/RFQ_Create_Update)
  @TestVisible
  private static final String ENDPOINT_DEV_NAME = 'RFQ_Status';
  // CPI/SAP can be slow on a full RFQ read; the platform maximum is 120 s
  @TestVisible
  private static final Integer CALLOUT_TIMEOUT_MS = 60000;

  private static final String KEY_RESPONSE = 'ZGBSDFM_SFDC_RFQ_STATUSResponse';
  // Generic wrapper element CPI's XML-to-JSON step puts around the reply ({"root": {...}})
  private static final String KEY_ROOT = 'root';
  private static final String KEY_ITEM = 'item';
  private static final String KEY_ROW = 'ROW';
  private static final String KEY_RETURN = 'ET_RETURN';
  private static final String KEY_RFQ_STATUS = 'ET_RFQ_STATUS';
  private static final String KEY_RFQ_ID = 'RFQ_ID';
  private static final String KEY_MESSAGE = 'MESSAGE';
  // SAP / CPI spellings -> wrapper names, applied only when the wrapper name is not present:
  //  - FEAS_STATUS: WSDL name of the feasibility status (CPI response sheet name FEASB_STATUS)
  //  - FEASIBIITY: spelling of the feasibility table in the CPI reply (2026-11-17)
  private static final Map<String, String> KEY_ALIASES = new Map<String, String>{
    'FEAS_STATUS' => 'FEASB_STATUS',
    'FEASIBIITY' => 'FEASIBILITY'
  };
  // Table parameters of the response that CPI may collapse to an empty string / null / bare array
  private static final Set<String> TABLE_KEYS = new Set<String>{
    KEY_RETURN,
    KEY_RFQ_STATUS,
    'FEASIBILITY',
    'STAGES'
  };
  // Upper bound for nested wrapper elements (e.g. root -> ZGBSDFM_SFDC_RFQ_STATUSResponse)
  private static final Integer MAX_WRAPPER_DEPTH = 3;
  private static final Integer LOG_BODY_LENGTH = 500;

  // Sends one IT_FILTER item per entry to SAP and returns the typed result.
  // Never throws: callout, HTTP and parse failures are reported through statusCode / message.
  public static NpdRfqStatusWrapper.Result fetchStatus(
    List<NpdRfqStatusWrapper.FilterItem> filters
  ) {
    NpdRfqStatusWrapper.Result result = new NpdRfqStatusWrapper.Result();
    result.rfqs = new List<NpdRfqStatusWrapper.RfqStatus>();

    if (filters == null || filters.isEmpty()) {
      result.statusCode = 400;
      result.message = 'Error: At least one RFQ filter is required.';
      result.responseBody = result.message;
      return result;
    }

    String requestBody = buildRequestBody(filters);
    result.payload = requestBody;

    HttpResponse res;
    try {
      String accessToken = SAPIntegration.getAccessToken();
      if (String.isEmpty(accessToken)) {
        result.statusCode = 401;
        result.responseBody = 'Error';
        result.message = 'Error getting access to SAP';
        logFailure('fetchStatus', 'AccessToken', result.message);
        return result;
      }

      HttpRequest req = new HttpRequest();
      req.setEndpoint(HttpUtil.buildEndpoint(ENDPOINT_DEV_NAME));
      req.setMethod('POST');
      req.setHeader('Authorization', 'Bearer ' + accessToken);
      req.setHeader('Content-Type', 'application/json');
      req.setTimeout(CALLOUT_TIMEOUT_MS);
      req.setBody(requestBody);
      res = new Http().send(req);
    } catch (Exception e) {
      // Network error, timeout or missing API_Endpoint__mdt row
      result.statusCode = 500;
      result.responseBody = 'Error: ' + e.getMessage();
      result.message = 'Error: ' + e.getMessage();
      logFailure('fetchStatus', e.getTypeName(), result.message);
      return result;
    }

    result.statusCode = res.getStatusCode();
    Integer httpStatus = res.getStatusCode();
    result.responseBody = res.getBody();

    if (result.statusCode != 200) {
      result.message = String.isNotBlank(res.getBody())
        ? res.getBody()
        : 'Failed to fetch SAP RFQ status.';
      // Log status and body size only, never the body itself
      logFailure(
        'fetchStatus',
        'HTTP ' + result.statusCode,
        'SAP RFQ status call failed: HTTP ' +
          result.statusCode +
          ', response body length ' +
          bodyLength(res.getBody())
      );
      return result;
    }

    try {
      NpdRfqStatusWrapper.RfqStatusResponse parsed = parseResponse(
        res.getBody()
      );
      if (parsed.ET_RFQ_STATUS != null && parsed.ET_RFQ_STATUS.item != null) {
        result.rfqs = parsed.ET_RFQ_STATUS.item;
      }
      NpdSapStageService.applyEffectiveStatus(result.rfqs);
      if (
        parsed.ET_RETURN != null &&
        parsed.ET_RETURN.item != null &&
        !parsed.ET_RETURN.item.isEmpty()
      ) {
        result.returnType = parsed.ET_RETURN.item[0].TYPE;
        result.returnMessage = parsed.ET_RETURN.item[0].MESSAGE;
      }
      result.message = null;
    } catch (Exception e) {
      result.rfqs = new List<NpdRfqStatusWrapper.RfqStatus>();
      result.statusCode = 500;
      result.message =
        'Error: Failed to parse SAP RFQ status response. ' + e.getMessage();
      logFailure(
        'parseResponse',
        e.getTypeName(),
        'Failed to parse SAP RFQ status response: ' +
          e.getMessage() +
          ' (HTTP ' +
          httpStatus +
          ', response body length ' +
          bodyLength(res.getBody()) +
          ')'
      );
    }
    return result;
  }

  // Filter item for one Opportunity: RFQ_ID always; SALES_ORG / DIVISION only when filled
  // (the picklist API values of Sales_Org__c / Division__c are the SAP codes).
  public static NpdRfqStatusWrapper.FilterItem buildFilter(Opportunity opp) {
    NpdRfqStatusWrapper.FilterItem item = new NpdRfqStatusWrapper.FilterItem();
    item.RFQ_ID = opp.SAP_RFQ_Number__c == null
      ? null
      : opp.SAP_RFQ_Number__c.trim();
    if (String.isNotBlank(opp.Sales_Org__c)) {
      item.SALES_ORG = opp.Sales_Org__c.trim();
    }
    if (String.isNotBlank(opp.Division__c)) {
      item.DIVISION = opp.Division__c.trim();
    }
    return item;
  }

  // Request body for xsd:element ZGBSDFM_SFDC_RFQ_STATUS; unset fields are suppressed (SAP requirement).
  public static String buildRequestBody(
    List<NpdRfqStatusWrapper.FilterItem> filters
  ) {
    NpdRfqStatusWrapper.RfqStatusRequest req = new NpdRfqStatusWrapper.RfqStatusRequest();
    req.IT_FILTER = new NpdRfqStatusWrapper.FilterTable();
    req.IT_FILTER.item = filters;
    return JSON.serialize(req, true);
  }

  // Returns the row of the result whose RFQ_ID equals rfqNumber ignoring leading zeros, or null.
  public static NpdRfqStatusWrapper.RfqStatus findRow(
    NpdRfqStatusWrapper.Result result,
    String rfqNumber
  ) {
    String wanted = stripZeros(rfqNumber);
    if (result == null || result.rfqs == null || String.isBlank(wanted)) {
      return null;
    }
    for (NpdRfqStatusWrapper.RfqStatus row : result.rfqs) {
      if (row != null && wanted.equals(stripZeros(row.RFQ_ID))) {
        return row;
      }
    }
    return null;
  }

  // Parses the CPI reply into the typed response. Accepted shapes:
  //  - {"ET_RETURN":{"item":[...]},"ET_RFQ_STATUS":{"item":[...]}} (arrays), optionally wrapped in
  //    "root" and/or ZGBSDFM_SFDC_RFQ_STATUSResponse (with or without a namespace prefix) or double-encoded
  //    as a JSON string
  //  - the CPI reply as sent since 2026-11-17: {"root":{"ET_RETURN":{"item":[{BAPIRET2 fields + the RFQ row
  //    fields (OPP_CODE, RFQ_ID, RFQ_STATUS, ..., MESSAGE, FEASIBIITY)}]}}} - ET_RETURN rows that carry an
  //    RFQ_ID are read as ET_RFQ_STATUS rows when ET_RFQ_STATUS has none (see liftMergedRfqRows)
  //  - tolerated variations: a single object instead of an item list, a row object without "item", an empty
  //    string / null for an empty table (ET_RETURN / ET_RFQ_STATUS / FEASIBILITY), a bare array in place of
  //    the table object, numbers / booleans in place of string values, the spellings in KEY_ALIASES
  // A blank body yields an empty response. Malformed or unrecognised bodies throw.
  @TestVisible
  private static NpdRfqStatusWrapper.RfqStatusResponse parseResponse(
    String responseBody
  ) {
    if (String.isBlank(responseBody)) {
      return new NpdRfqStatusWrapper.RfqStatusResponse();
    }
    String body = responseBody.trim();
    Object parsed = JSON.deserializeUntyped(body);

    // CPI can return the payload as a JSON string (double-encoded JSON)
    if (parsed instanceof String) {
      String innerBody = ((String) parsed).trim();
      if (String.isBlank(innerBody)) {
        return new NpdRfqStatusWrapper.RfqStatusResponse();
      }
      parsed = JSON.deserializeUntyped(innerBody);
    }
    if (parsed == null) {
      return new NpdRfqStatusWrapper.RfqStatusResponse();
    }
    if (!(parsed instanceof Map<String, Object>)) {
      throw new JSONException(
        'Unexpected response format (not a JSON object).'
      );
    }

    Map<String, Object> root = unwrapResponseElement(
      (Map<String, Object>) parsed
    );
    normalizeNode(root);
    liftMergedRfqRows(root);
    return (NpdRfqStatusWrapper.RfqStatusResponse) JSON.deserialize(
      JSON.serialize(root),
      NpdRfqStatusWrapper.RfqStatusResponse.class
    );
  }

  // Unwraps wrapper elements around the reply, up to MAX_WRAPPER_DEPTH levels: "root" (CPI XML-to-JSON),
  // "ZGBSDFM_SFDC_RFQ_STATUSResponse" and namespace-prefixed variants such as "n0:ZGBSDFM_SFDC_RFQ_STATUSResponse".
  private static Map<String, Object> unwrapResponseElement(
    Map<String, Object> root
  ) {
    Map<String, Object> current = root;
    for (Integer depth = 0; depth < MAX_WRAPPER_DEPTH; depth++) {
      Map<String, Object> unwrapped = null;
      for (String key : current.keySet()) {
        Boolean isWrapper =
          key.equals(KEY_RESPONSE) ||
          key.endsWith(':' + KEY_RESPONSE) ||
          key.equalsIgnoreCase(KEY_ROOT);
        if (isWrapper && current.get(key) instanceof Map<String, Object>) {
          unwrapped = (Map<String, Object>) current.get(key);
          break;
        }
      }
      if (unwrapped == null) {
        break;
      }
      current = unwrapped;
    }
    return current;
  }

  // CPI currently returns the RFQ row inside the ET_RETURN row (same "item", no ET_RFQ_STATUS table).
  // When ET_RFQ_STATUS has no rows, every ET_RETURN row with an RFQ_ID is copied into ET_RFQ_STATUS.
  // MESSAGE of such a row is the RFQ row message (e.g. "No feasibility created yet for this RFQ"), so it is
  // kept on the RFQ row and removed from the ET_RETURN row; TYPE stays on ET_RETURN.
  // Runs after normalizeNode, so the rows are already normalized. A correctly split reply is left unchanged.
  private static void liftMergedRfqRows(Map<String, Object> root) {
    List<Object> rfqRows = tableRows(root, KEY_RFQ_STATUS);
    if (!rfqRows.isEmpty()) {
      return;
    }
    List<Object> lifted = new List<Object>();
    for (Object row : tableRows(root, KEY_RETURN)) {
      Map<String, Object> returnRow = (Map<String, Object>) row;
      Object rfqId = returnRow.get(KEY_RFQ_ID);
      if (rfqId instanceof String && String.isNotBlank((String) rfqId)) {
        lifted.add(new Map<String, Object>(returnRow));
        returnRow.remove(KEY_MESSAGE);
      }
    }
    if (!lifted.isEmpty()) {
      root.put(KEY_RFQ_STATUS, new Map<String, Object>{ KEY_ITEM => lifted });
    }
  }

  // Rows of a normalized table of the response root, or an empty list.
  private static List<Object> tableRows(Map<String, Object> root, String key) {
    Object table = root.get(key);
    if (table instanceof Map<String, Object>) {
      Object items = ((Map<String, Object>) table).get(KEY_ITEM);
      if (items instanceof List<Object>) {
        return (List<Object>) items;
      }
    }
    return new List<Object>();
  }

  // Recursively reshapes one object (response root or table row) in place so it fits the typed wrapper:
  //  - KEY_ALIASES spellings -> wrapper names (only when the wrapper name is not present)
  //  - table keys (ET_RETURN / ET_RFQ_STATUS / FEASIBILITY): String / null -> removed, otherwise -> {"item": rows}
  //    (see addRows)
  //  - ROW (Integer in the wrapper): numeric text -> Integer, anything else removed
  //  - other numeric / boolean scalars -> String (all wrapper values are strings)
  private static void normalizeNode(Map<String, Object> node) {
    for (String alias : KEY_ALIASES.keySet()) {
      if (node.containsKey(alias)) {
        Object aliasValue = node.remove(alias);
        String target = KEY_ALIASES.get(alias);
        if (!node.containsKey(target)) {
          node.put(target, aliasValue);
        }
      }
    }
    for (String key : new List<String>(node.keySet())) {
      Object value = node.get(key);
      if (TABLE_KEYS.contains(key)) {
        normalizeTable(node, key, value);
      } else if (key.equals(KEY_ROW)) {
        if (value instanceof String) {
          String text = ((String) value).trim();
          if (text.isNumeric()) {
            node.put(key, Integer.valueOf(text));
          } else {
            node.remove(key);
          }
        }
      } else if (
        value != null &&
        !(value instanceof String) &&
        !(value instanceof Map<String, Object>) &&
        !(value instanceof List<Object>)
      ) {
        node.put(key, String.valueOf(value));
      }
    }
  }

  private static void normalizeTable(
    Map<String, Object> parent,
    String key,
    Object value
  ) {
    if (
      !(value instanceof List<Object>) && !(value instanceof Map<String, Object>)
    ) {
      // <TABLE/> without <item> children (empty string / null) or an unexpected scalar
      parent.remove(key);
      return;
    }
    List<Object> rows = new List<Object>();
    addRows(value, rows);
    parent.put(key, new Map<String, Object>{ KEY_ITEM => rows });
  }

  // Collects the normalized row objects of a table value, whatever the nesting:
  // {"item": [...]}, {"item": {...}}, [...], [{"item": {...}}, ...] or a row object without "item".
  // Strings / nulls / empty objects add nothing.
  private static void addRows(Object value, List<Object> rows) {
    if (value instanceof List<Object>) {
      for (Object element : (List<Object>) value) {
        addRows(element, rows);
      }
    } else if (value instanceof Map<String, Object>) {
      Map<String, Object> node = (Map<String, Object>) value;
      if (node.containsKey(KEY_ITEM)) {
        addRows(node.get(KEY_ITEM), rows);
      } else if (!node.isEmpty()) {
        normalizeNode(node);
        rows.add(node);
      }
    }
  }

  // True when the SAP row belongs to this Opportunity. SAP keeps the keys Salesforce sends when it creates the
  // NPD (NdpTransformer): OPP_CODE = the Opportunity record Id, OPP_NAME = the PGP number (Opportunity_Id__c).
  // Every key SAP fills must match: OPP_CODE the record Id (15- or 18-character), OPP_NAME the PGP number (trimmed,
  // case-insensitive). A row with both keys blank is accepted. A record Id from another org or a PGP number in
  // OPP_CODE does not match.
  public static Boolean belongsToOpportunity(
    NpdRfqStatusWrapper.RfqStatus row,
    Opportunity opp
  ) {
    if (row == null || opp == null) {
      return false;
    }
    Boolean noCode = String.isBlank(row.OPP_CODE);
    Boolean noName = String.isBlank(row.OPP_NAME);
    if (noCode && noName) {
      return true;
    }
    if (!noCode && !isSameRecordId(row.OPP_CODE, opp.Id)) {
      return false;
    }
    if (!noName) {
      String pgp = opp.Opportunity_Id__c == null
        ? null
        : opp.Opportunity_Id__c.trim();
      if (String.isBlank(pgp) || !pgp.equalsIgnoreCase(row.OPP_NAME.trim())) {
        return false;
      }
    }
    return true;
  }

  // True when the text is a valid Salesforce Id (15 or 18 characters) equal to recordId.
  private static Boolean isSameRecordId(String text, Id recordId) {
    if (recordId == null) {
      return false;
    }
    try {
      return Id.valueOf(text.trim()) == recordId;
    } catch (Exception e) {
      // Not an Id (e.g. a PGP number)
      return false;
    }
  }

  private static Integer bodyLength(String body) {
    return body == null ? 0 : body.length();
  }

  // Removes leading zeros and whitespace ('0000100234' -> '100234'); null-safe.
  private static String stripZeros(String value) {
    return value == null ? null : value.trim().replaceFirst('^0+', '');
  }

  // Writes one Error_Log__c row (no payload, only the failure text). Never throws.
  private static void logFailure(
    String methodName,
    String errorType,
    String message
  ) {
    try {
      ExceptionLogger.logError(
        'NpdRfqStatusService',
        methodName,
        errorType,
        null,
        message == null ? null : message.abbreviate(LOG_BODY_LENGTH),
        false
      );
    } catch (Exception logEx) {
      // Logging must never break the caller
      System.debug(
        LoggingLevel.WARN,
        'NpdRfqStatusService: could not write Error_Log__c: ' +
        logEx.getMessage()
      );
    }
  }
}