// SapIncoLocationController: Controller for the sapIncoLocationPicker LWC.
// Fetches the Inco Terms locations live from SAP via CPI (nothing is stored in Salesforce).
// SAP needs no Salesforce data for this call, so the request body is always an empty JSON object {}.
// Endpoint: API_Endpoint__mdt 'Incoterm_Location' on the SAP_Endpoint Named Credential, Bearer token from SAP_Token.
// CPI response: { "root": { "Sales_Details": [ { "LOCATION_ID": ..., "LOCATION_DESCR": ..., ... } ] } }.
// The LWC writes the selected row's LOCNO (SAP LOCATION_ID) into Sales_Area__c.Inco_Terms_Location_ID_1__c.
public with sharing class SapIncoLocationController {
  // Endpoint developer name in API_Endpoint__mdt for the Incoterm Location CPI endpoint
  private static final String ENDPOINT_DEV_NAME = 'Incoterm_Location';

  // Callout timeout in milliseconds (maximum allowed)
  private static final Integer TIMEOUT_MS = 60000;

  // Request body sent to SAP: no business data, as confirmed by SAP
  private static final String REQUEST_BODY = '{}';

  // Temporary testing switch while CPI is unavailable: Custom Label SAP_Inco_Location_Sample_Data = TRUE returns
  // SAMPLE_RESPONSE instead of calling CPI. Keep the label FALSE once CPI works.
  @TestVisible
  private static Boolean sampleDataOverride;

  // Same shape CPI returns: { "root": { "Sales_Details": [ ... ] } }
  private static final String SAMPLE_RESPONSE =
    '{"root": {"Sales_Details": [' +
    '{"LOCATION_ID": "0006000023", "LOCATION_DESCR": "PGL 1130", "LOC_TYPE": "1021", "PARTNER": "0006000023",' +
    ' "PARTNER_NAME": "PGL 1130"},' +
    '{"LOCATION_ID": "PORT_HAZIRA", "LOCATION_DESCR": "PORT HAZIRA", "LOC_TYPE": "1100", "PARTNER": "",' +
    ' "PARTNER_NAME": ""},' +
    '{"LOCATION_ID": "PORT_MUNDRA", "LOCATION_DESCR": "PORT MUNDRA", "LOC_TYPE": "1100", "PARTNER": "",' +
    ' "PARTNER_NAME": ""}' +
    ']}}';

  // One location row as returned to the LWC. SAP sends LOCATION_ID, LOC_TYPE, LOCATION_DESCR, PARTNER, PARTNER_NAME;
  // parseLocations maps them onto LOCNO, LOCT, LOCDESC (the names the LWC columns use).
  public class LocationRow {
    @AuraEnabled
    public String LOCNO;
    @AuraEnabled
    public String LOCT;
    @AuraEnabled
    public String LOCDESC;
    @AuraEnabled
    public String PARTNER;
    @AuraEnabled
    public String PARTNER_NAME;
  }

  // Returns the SAP locations. Returns an empty list when SAP finds none.
  // salesAreaId is the record the picker was opened from (the LWC saves the picked LOCNO on it); no Sales Area data is sent to SAP.
  // Throws AuraHandledException with a readable message for a missing Id, SAP errors and timeouts.
  @AuraEnabled
  public static List<LocationRow> getLocations(Id salesAreaId) {
    if (salesAreaId == null) {
      throw error('Sales Area ID is required.');
    }

    if (useSampleData()) {
      System.debug(
        'SapIncoLocationController sample data (CPI not called). Request would be: ' +
        REQUEST_BODY
      );
      return parseLocations(SAMPLE_RESPONSE);
    }
    return parseLocations(send(REQUEST_BODY));
  }

  private static Boolean useSampleData() {
    if (sampleDataOverride != null) {
      return sampleDataOverride;
    }
    return 'TRUE'.equalsIgnoreCase(System.Label.SAP_Inco_Location_Sample_Data);
  }

  // Sends the request to CPI and returns the response body. Throws a readable error for anything but HTTP 200.
  private static String send(String requestBody) {
    String accessToken = SAPIntegration.getAccessToken();
    if (String.isEmpty(accessToken)) {
      throw error('Could not connect to SAP. Please try again later.');
    }

    HttpResponse res;
    try {
      HttpRequest req = new HttpRequest();
      req.setEndpoint(HttpUtil.buildEndpoint(ENDPOINT_DEV_NAME));
      req.setMethod('POST');
      req.setTimeout(TIMEOUT_MS);
      req.setHeader('Authorization', 'Bearer ' + accessToken);
      req.setHeader('Content-Type', 'application/json');
      req.setBody(requestBody);
      res = new Http().send(req);
    } catch (Exception e) {
      String message = e.getMessage() == null
        ? ''
        : e.getMessage().toLowerCase();
      if (message.contains('timed out')) {
        throw error('SAP did not respond in time. Please try again.');
      }
      throw error('Could not reach SAP: ' + e.getMessage());
    }

    System.debug('SapIncoLocationController Request: ' + requestBody);
    System.debug(
      'SapIncoLocationController Response Status: ' + res.getStatusCode()
    );
    System.debug('SapIncoLocationController Response Body: ' + res.getBody());

    if (res.getStatusCode() != 200) {
      throw error(
        'SAP returned an error (HTTP ' +
          res.getStatusCode() +
          '). Please try again or contact your administrator.'
      );
    }
    return res.getBody();
  }

  // Accepts the CPI shape { "root": { "Sales_Details": [...] } } and, for safety, { "locations": [...] } or a bare
  // array [...]. Sales_Details may be a single object instead of an array (CPI does this when SAP returns one row).
  // Each row may use SAP's field names (LOCATION_ID, ...) or the LWC's (LOCNO, ...).
  @TestVisible
  private static List<LocationRow> parseLocations(String body) {
    List<LocationRow> rows = new List<LocationRow>();
    if (String.isBlank(body)) {
      return rows;
    }
    Object parsed;
    try {
      parsed = JSON.deserializeUntyped(body.trim());
    } catch (JSONException e) {
      throw error('SAP returned a response that could not be read.');
    }

    Object rawRows = parsed;
    if (parsed instanceof Map<String, Object>) {
      Map<String, Object> top = (Map<String, Object>) parsed;
      if (top.containsKey('locations')) {
        rawRows = top.get('locations');
      } else if (top.get('root') instanceof Map<String, Object>) {
        rawRows = ((Map<String, Object>) top.get('root')).get('Sales_Details');
      } else {
        rawRows = null;
      }
    }

    List<Object> items = new List<Object>();
    if (rawRows instanceof List<Object>) {
      items = (List<Object>) rawRows;
    } else if (rawRows instanceof Map<String, Object>) {
      items.add(rawRows);
    }

    for (Object item : items) {
      if (item instanceof Map<String, Object>) {
        rows.add(toRow((Map<String, Object>) item));
      }
    }
    return rows;
  }

  // Maps one SAP row onto LocationRow, accepting SAP's field names first and the LWC's names as a fallback
  private static LocationRow toRow(Map<String, Object> item) {
    LocationRow row = new LocationRow();
    row.LOCNO = pick(item, 'LOCATION_ID', 'LOCNO');
    row.LOCT = pick(item, 'LOC_TYPE', 'LOCT');
    row.LOCDESC = pick(item, 'LOCATION_DESCR', 'LOCDESC');
    row.PARTNER = pick(item, 'PARTNER', 'PARTNER');
    row.PARTNER_NAME = pick(item, 'PARTNER_NAME', 'PARTNER_NAME');
    return row;
  }

  // Value of sapKey, or of fallbackKey when sapKey is absent, as a String (null when neither is present)
  private static String pick(
    Map<String, Object> item,
    String sapKey,
    String fallbackKey
  ) {
    Object value = item.containsKey(sapKey)
      ? item.get(sapKey)
      : item.get(fallbackKey);
    return value == null ? null : String.valueOf(value);
  }

  // AuraHandledException with the message also set for Apex (tests and logs read getMessage())
  private static AuraHandledException error(String message) {
    AuraHandledException e = new AuraHandledException(message);
    e.setMessage(message);
    return e;
  }
}