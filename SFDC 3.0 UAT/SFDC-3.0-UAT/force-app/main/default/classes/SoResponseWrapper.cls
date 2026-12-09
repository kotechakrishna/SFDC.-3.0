public class SoResponseWrapper {
    public class eReturnWrapper{
        public E_RETURN E_RETURN {get; set;}
    }
    
   public class E_RETURN {
		public String TYPE { get; set; }
		public String ID{ get; set; }
		public String MESSAGE { get; set; }	//Opportunity updated in SAP
		public String LOG_NO { get; set; }	//
		public String LOG_MSG_NO { get; set; }	//000000
		public String MESSAGE_V1 { get; set; }	//
		public String MESSAGE_V2 { get; set; }	//
		public String MESSAGE_V3 { get; set; }	//
		public String MESSAGE_V4 { get; set; }	//
		public String PARAMETER { get; set; }	//
		public String ROW { get; set; }	//0
		public String FIELD { get; set; }
	}
}