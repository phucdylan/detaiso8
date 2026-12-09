EV CHARGING MANAGEMENT SYSTEM - GOI CAP NHAT TIEP THEO
Ngay tao: 09-12-2026

1. FILE TRONG GOI
- EV08_UserWeb_Auth_Vehicle_QR_password_toggle.html
  User Web: dang nhap/dang ky, hien-an mat khau, them xe, nhan QR station=1/2/3,
  chon xe va gui yeu cau tham gia/huy hang doi tai khoan. Guest FIFO cu duoc giu.
  Them thong bao hoan tat phien sac khi trang User Web dang mo va nguoi dung da cap quyen Notification.

- EV08_NodeRED_Account_Queue_Auth_final.json
  Flow JSON tham chieu: endpoint account-queue, xac minh Bearer token voi Supabase Auth,
  RPC queue_join_account/queue_cancel_account/queue_snapshot_account; bo sung OPTIONS
  cho CORS va tra vehicleId ve User Web.
  LUU Y: day la file flow de review/import, KHONG phai flow da duoc deploy vao Render.
  Can doi chieu voi flow dang chay truoc khi import de tranh ghi de cac thay doi moi.

- EV08_overstay_notification.sql
  SQL tao overstay record sau 5 phut ke tu ended_at cua session COMPLETED va ham
  confirm_overstay_release chi cho service_role. Trigger da duoc ap dung vao Supabase
  va da kiem thu bang du lieu tam; du lieu kiem thu da duoc xoa sau test.

2. NHUNG GI DA DUOC AP DUNG VA KIEM TRA
- Supabase: queue_join_account duoc sua de JOIN lap lai tai cung tram tra ve luot dang co,
  khong tao them luot trung; neu xe dang cho o tram khac thi tu choi.
- Quyen EXECUTE cua ba RPC queue tai khoan: anon/authenticated = false,
  service_role = true.
- Trigger overstay da ton tai; ham xac nhan giai phong chi service_role duoc goi.
- Da chay test tao session tam -> COMPLETED -> tao overstay ACTIVE -> confirm RELEASED;
  truy van sau test xac nhan khong con dong test.
- JavaScript trong User Web da duoc parse syntax; JSON Node-RED parse thanh cong.

3. VIEC CHUA DUOC DEPLOY
- User Web Render static site dang autoDeploy=yes tu GitHub main; deploy live hien tai la
  commit cu (27-11-2026). Can thay index.html tren repo phucdylan/detaiso8 bang file HTML
  trong goi va push commit; sau do Render se tu deploy.
- Node-RED Render web service dang autoDeploy=no. File JSON trong goi chua duoc import vao
  flow live. Hay export backup flow live truoc, so sanh va chi import phan node moi/sua doi.
  Khong deploy flow JSON nguyen bo neu chua doi chieu voi flow live.
- Kiem tra lai Render Environment Variables: SUPABASE_URL va SUPABASE_SERVICE_ROLE_KEY
  phai ton tai (key chi o server, tuyet doi khong dua vao HTML).

4. GIOI HAN THONG BAO
- Phien ban HTML hien tai dung Notification API khi User Web dang mo va nguoi dung da cho phep.
  Day chua phai Web Push khi tat tab/thoat trinh duyet.
- Push that su can service worker, VAPID public/private keys, luu subscription,
  va dich vu gui push o server/Edge Function. Render service hien tai chua co VAPID keys.
  Khong tu tao/gia lap key hoac dua private key vao frontend.

5. LUONG NGHIEM THU SAU DEPLOY
- Mo https://detaiso8-1.onrender.com/?station=1 (doi 2/3 de test tung QR).
- Dang nhap tai khoan da co xe; xac nhan QR hien dung tram va danh sach xe.
- Chon xe; nhan Tham gia hang doi; kiem tra queue entry trong Supabase co user_id va vehicle_id.
- Tai cung tram tai khoan, refresh trang, kiem tra snapshot tra dung queueId/status/vehicleId.
- Huy luot WAITING/CALLED; kiem tra status CANCELLED va FIFO goi nguoi tiep theo theo logic hien tai.
- Test guest queue rieng de dam bao guest_id/ev_guest_id van hoat dong.
- Test Notification khi trang dang mo; Web Push khi tat trang chua duoc cam ket.
- Khi mot charging_session chuyen sang COMPLETED, overstay_records se tao ban ghi ACTIVE co
  overstay_started_at = ended_at + 5 phut. Admin chi xac nhan RELEASED sau thoi diem nay.

6. KHONG THAY DOI
- Khong doi CloudAMQP sang Mosquitto.
- Khong tu dong tao/xoa station theo MQTT presence.
- Khong tu dong bat dau sac chi vi chon xe/tham gia hang doi.
- Khong tu dong xac nhan xe da roi tram; admin van xac nhan thu cong.
- Khong them thanh toan, dat lich, OCPP hoac BMS vao pham vi nay.
