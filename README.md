# PBL5_docker — Hệ thống giám sát giao thông

Ứng dụng phát hiện và quản lý vi phạm giao thông bằng YOLO, OpenCV, FastAPI, React và MongoDB, triển khai bằng Docker Compose.

Đây là bản source Docker của dự án đang chạy. Phần triển khai K3s, Ansible và OpenVPN thuộc phần hạ tầng riêng; repository này chưa tự động dựng một cụm K3s HA.

## Tính năng hiện tại

- Giám sát nhiều nguồn camera hoặc file video được phục vụ qua HTTP.
- Nhận diện phương tiện, biển số, vượt đèn đỏ, không đội mũ và tốc độ.
- Theo dõi, xác nhận hoặc bỏ qua hồ sơ vi phạm.
- File video kết thúc thì dừng stream; nguồn trực tiếp có cơ chế kết nối lại.
- Danh sách đọc đủ các trang dữ liệu, hiển thị 10 hồ sơ mỗi trang, không cắt ở 100 hồ sơ.
- Danh sách chỉ tải metadata và ảnh thu nhỏ; ảnh gốc được tải khi mở chi tiết để giảm RAM.
- Khóa khởi tạo và suy luận cho các model dùng chung giữa nhiều luồng camera.

## Cấu trúc

```text
backend/                  FastAPI, streaming, YOLO, OCR, tracking
backend/models/           Trọng số AI dùng trong dự án
frontend/                 React, TypeScript, Ant Design
mongo-service/            HTTP API truy cập MongoDB
n8n/workflows/            Workflow thông báo Discord mẫu
Dockerfile và Compose     Cấu hình build và chạy các dịch vụ
deploy-scripts/            Script triển khai và tiện ích demo
```

Các model được kèm theo:

- `backend/models/best1.pt`: nhận diện phương tiện và đối tượng giao thông.
- `backend/models/number_license_model.pt`: model OCR được cấu hình trong `backend/config/server.yaml`.
- `backend/models/license_plate.pt`: trọng số biển số đi kèm dự án.

## Chuẩn bị cấu hình

```bash
git clone https://github.com/duyhieutr/PBL5_docker.git
cd PBL5_docker
cp .env.example .env
cp backend/.env.example backend/.env
cp frontend/.env.example frontend/.env
cp mongo-service/.env.example mongo-service/.env
```

Đặt **cùng một mật khẩu MongoDB** trong:

- `.env`: biến `MONGO_ROOT_PASSWORD`.
- `mongo-service/.env`: biến `MONGO_PASSWORD`.

Giá trị `change_this_password` chỉ là mẫu. Cấu hình thực tế, khóa dùng chung MongoDB và các bản sao dữ liệu không được đưa lên Git.

Để `MONGO_URI=` trống khi chạy một MongoDB độc lập. Frontend để `VITE_API_BASE=` trống sẽ tự dùng hostname đang mở trong trình duyệt, cổng backend 8000.

## Chạy trên một máy

Cần Docker và Docker Compose. File backend hiện có yêu cầu GPU NVIDIA qua NVIDIA Container Toolkit. Nếu chạy CPU, cần bỏ mục `deploy.resources.reservations.devices` trong một bản cấu hình riêng trước khi khởi động.

```bash
docker compose -f docker-compose.mongo.yml -f docker-compose.backend.yml -f docker-compose.frontend.yml up -d --build
```

Truy cập:

| Dịch vụ | Địa chỉ |
| --- | --- |
| Giao diện | http://localhost:3000 |
| Backend và tài liệu API | http://localhost:8000/docs |
| Mongo API | http://localhost:8002/docs |

Xem log backend:

```bash
docker logs -f traffic_backend
```

Dừng các dịch vụ của cấu hình này:

```bash
docker compose -f docker-compose.mongo.yml -f docker-compose.backend.yml -f docker-compose.frontend.yml down
```

## Cấu hình HA đang dùng

`docker-compose.ha.yml` ghi lại cấu hình máy ứng dụng với MongoDB 4.4 replica set `rs0`. Backend trong cấu hình này chạy không có `--reload` và không yêu cầu GPU trong Compose.

Mô hình demo hiện tại:

```text
Máy tính 1: ứng dụng + MongoDB
Máy tính 2: ứng dụng dự phòng + MongoDB
Jetson: HTTP video trên thẻ SD + MongoDB arbiter
Keepalived: IP ảo cho hai máy tính
```

Trước khi dùng file HA cần có:

1. Một MongoDB replica set đã được khởi tạo với hostname/IP đúng của các máy.
2. File `mongo-keyfile` dùng chung và quyền truy cập phù hợp cho tiến trình MongoDB.
3. `MONGO_URI` trong `mongo-service/.env` trỏ đến các thành viên replica set, có `replicaSet=rs0&authSource=admin`.
4. Keepalived và kiểm tra sức khỏe được cấu hình trên hai máy tính.

File Compose này không tự tạo replica set, arbiter, OpenVPN hoặc Keepalived. Không dùng lẫn MongoDB 7.0 của cấu hình một máy và MongoDB 4.4 của cấu hình HA trên cùng dữ liệu/volume.

Sau khi hoàn tất các điều kiện trên:

```bash
docker compose -f docker-compose.ha.yml up -d --build
```

Tiện ích `deploy-scripts/fix-keepalived-check.sh` chỉnh kiểm tra sức khỏe của cấu hình Keepalived sẵn có, có sao lưu trước khi thay đổi. Cần đọc script trước khi chạy bằng quyền quản trị; script không cài mới toàn bộ Keepalived.

## Video demo từ Jetson/thẻ SD

`deploy-scripts/jetson-video-server.py` tương thích Python 3.6, phục vụ nhiều kết nối HTTP đồng thời và xử lý trường hợp client ngắt kết nối.

```bash
python3 deploy-scripts/jetson-video-server.py /duong-dan-the-SD/videos
```

Trong **Cấu hình**, thêm nguồn video theo dạng `http://IP_JETSON:8080/video.mp4`. Các file video demo và hồ sơ vi phạm thực tế được giữ ngoài Git.

Khi file kết thúc, backend ghi:

```text
🏁 Video đã hết, dừng stream
```

Làm mới trang hoặc mở lại luồng sẽ bắt đầu một lần phát mới và có thể tạo thêm hồ sơ vi phạm.

## N8N/Discord (tùy chọn)

Chạy `docker compose -f docker-compose.n8n.yml up -d`, mở cổng 8001 rồi import `n8n/workflows/chat discord.json`. Chọn credential/webhook Discord của bạn và kích hoạt workflow. Bản export đã bỏ liên kết credential và dữ liệu chạy thử.
