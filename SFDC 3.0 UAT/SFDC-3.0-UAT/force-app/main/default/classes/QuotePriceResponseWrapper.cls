public class QuotePriceResponseWrapper {
    public cls_ET_PRICE_LINE ET_PRICE_LINE;
	public cls_E_RETURN E_RETURN;
	public class cls_ET_PRICE_LINE {
		public cls_item[] item;
	}
	public class cls_item {
        public string QLIID;
		public String ITM_NUMBER;
        public String MATERIAL;
        public String QTY;
		public String COND_ST_NO;	
		public String COND_COUNT;	
		public String COND_TYPE;	 
		public String COND_VALUE;
        public string TOTAL_AMOUNT;
		public String CURRENCY2;	 
		public String COND_UNIT;	 
		public String COND_P_UNT;	 
		public String CURR_ISO;	 
		public String CD_UNT_ISO;	 
		public String REFOBJTYPE;	 
		public String REFOBJKEY;	 
		public String REFLOGSYS;	 
		public String APPLICATIO;	 
		public String CONPRICDAT;	 
		public String CALCTYPCON;	 
		public String SCALEBASIN;	 
		public String SCALBASVAL;	 
		public String UNITMEASUR;
        
	}
	public class cls_E_RETURN {
		public String TYPE;	 
		public String CODE;	 
		public String MESSAGE;	 
		public String LOG_NO;	 
		public String LOG_MSG_NO;	 
		public String MESSAGE_V1;	 
		public String MESSAGE_V2;	 
		public String MESSAGE_V3;	 
		public String MESSAGE_V4;	 
	}
	


}