//
//  GameType.h
//  Dopamine
//
//  Created by Laote on 2025/8/4.
//  Copyright © 2025 Laote. All rights reserved.
//
#include "Kernel/DSMemory.h"
#include <cmath>
#include <cstdint>
#ifndef GameType_h
#define GameType_h

typedef struct FVector2D {
    float X;
    float Y;

//    operator ImVec2() const {
//        return ImVec2(X, Y);
//    }

    // 默认构造函数
    FVector2D() : X(0), Y(0) {}

    // 带参数的构造函数
    FVector2D(float x, float y) : X(x), Y(y) {}

    // 返回零向量
    static FVector2D Zero() {
        return FVector2D(0.0f, 0.0f);
    }

    // 计算两个向量之间的距离
    static float Distance(const FVector2D& a, const FVector2D& b) {
        FVector2D vector = FVector2D(a.X - b.X, a.Y - b.Y);
        return std::sqrt((vector.X * vector.X) + (vector.Y * vector.Y));
    }

    // 重载 != 操作符
    bool operator!=(const FVector2D& src) const {
        return (src.X != X) || (src.Y != Y);
    }

    // 重载 + 操作符
    FVector2D operator+(const FVector2D& v) const {
        return FVector2D(X + v.X, Y + v.Y);
    }

    // 重载 - 操作符
    FVector2D operator-(const FVector2D& v) const {
        return FVector2D(X - v.X, Y - v.Y);
    }

    // 重载 / 操作符
    FVector2D operator/(const float A) const {
        return FVector2D(this->X / A, this->Y / A);
    }

    // 重载 += 操作符
    FVector2D& operator+=(const FVector2D& v) {
        X += v.X;
        Y += v.Y;
        return *this;
    }

    // 重载 * 操作符
    FVector2D operator*(float a) const {
        return FVector2D(X * a, Y * a);
    }

    // 重载 -= 操作符
    FVector2D& operator-=(const FVector2D& v) {
        X -= v.X;
        Y -= v.Y;
        return *this;
    }

    // 计算向量的大小（模）
    float Size() const {
        return std::sqrt((this->X * this->X) + (this->Y * this->Y));
    }

    // 标准化向量
    FVector2D Normalize() const {
        float size = this->Size();
        if (size == 0) return FVector2D::Zero();
        return *this / size;
    }

    // 根据屏幕大小标准化向量
    FVector2D NormalizeToScreenSize(float screenWidth, float screenHeight) const {
        return FVector2D(X / screenWidth, Y / screenHeight);
    }

    // 翻转Y坐标
    FVector2D FlipY(float screenHeight) const {
        return FVector2D(X, screenHeight - Y);
    }
} FVector2D;

typedef struct FVector3D {
    float X;
    float Y;
    float Z;

    FVector3D() {
        this->X = 0;
        this->Y = 0;
        this->Z = 0;
    }

    FVector3D(float x, float y, float z) {
        this->X = x;
        this->Y = y;
        this->Z = z;
    }

    float Size();

    FVector3D operator+(const FVector3D& v) const {
        return FVector3D(X + v.X, Y + v.Y, Z + v.Z);
    }

    FVector3D operator-(const FVector3D& v) const {
        return FVector3D(X - v.X, Y - v.Y, Z - v.Z);
    }

    bool operator==(const FVector3D& v) {
        return X == v.X && Y == v.Y && Z == v.Z;
    }

    bool operator!=(const FVector3D& v) {
        return !(X == v.X && Y == v.Y && Z == v.Z);
    }

    FVector3D operator-=(const FVector3D& A) {
        this->X -= A.X;
        this->Y -= A.Y;
        this->Z -= A.Z;
        return *this;
    }

    FVector3D operator-=(const float A) {
        this->X -= A;
        this->Y -= A;
        this->Z -= A;
        return *this;
    }

    FVector3D operator/(const float A) {
        return FVector3D(this->X / A, this->Y / A, this->Z / A);
    }

    static FVector3D Zero() {
        return FVector3D(0.0f, 0.0f, 0.0f);
    }

    static float Dot(FVector3D a, FVector3D b) {
        return a.X * b.X + a.Y * b.Y + a.Z * b.Z;
    }

    FVector3D operator*(float a) {
        return FVector3D(X * a, Y * a, Z * a);
    }

    static float Distance(FVector3D a, FVector3D b) {
        FVector3D vector = FVector3D(a.X - b.X, a.Y - b.Y, a.Z - b.Z);
        return sqrt(vector.X * vector.X + vector.Y * vector.Y + vector.Z * vector.Z);
    }
} FVector3D;

typedef struct FVector4D {
    float X;
    float Y;
    float Z;
    float W;
} FVector4D;

typedef struct FTransform {
    FVector4D Rotation;
    FVector3D Translation;
    FVector3D Scale3D;
} FTransform;

typedef struct FVectorRect {
    float X;
    float Y;
    float W;
    float H;
} FVectorRect;

typedef struct FRotator {
    float Pitch;
    float Yaw;
    float Roll;
} FRotator;

typedef struct FMinimalViewInfo {
    // DeltaForce UE dump:
    // CoreUObject.EncVector Location 0x0(0x10)
    // CoreUObject.Rotator   Rotation 0x10(0xC)
    // float                 FOV      0x1C(0x4)
    FVector3D Location;
    uint32_t LocationEncHandler;
    FRotator Rotation;
    float FOV;
} FMinimalViewInfo;

typedef struct D3DXMATRIX {
    float _11, _12, _13, _14;
    float _21, _22, _23, _24;
    float _31, _32, _33, _34;
    float _41, _42, _43, _44;
} D3DXMATRIX;

static D3DXMATRIX toMATRIX(FRotator rot) {
    float RadPitch, RadYaw, RadRoll, SP, CP, SY, CY, SR, CR;
    D3DXMATRIX M;
    RadPitch = rot.Pitch * M_PI / 180;
    RadYaw = rot.Yaw * M_PI / 180;
    RadRoll = rot.Roll * M_PI / 180;
    SP = sin(RadPitch);
    CP = cos(RadPitch);
    SY = sin(RadYaw);
    CY = cos(RadYaw);
    SR = sin(RadRoll);
    CR = cos(RadRoll);
    M._11 = CP * CY;
    M._12 = CP * SY;
    M._13 = SP;
    M._14 = 0.f;
    M._21 = SR * SP * CY - CR * SY;
    M._22 = SR * SP * SY + CR * CY;
    M._23 = -SR * CP;
    M._24 = 0.f;
    M._31 = -(CR * SP * CY + SR * SY);
    M._32 = CY * SR - CR * SP * SY;
    M._33 = CR * CP;
    M._34 = 0.f;
    M._41 = 0.f;
    M._42 = 0.f;
    M._43 = 0.f;
    M._44 = 1.f;
    
    return M;
}

static void getTheAxes(FRotator rot, FVector3D *x, FVector3D *y, FVector3D *z) {
    D3DXMATRIX M = toMATRIX(rot);
    x->X = M._11;
    x->Y = M._12;
    x->Z = M._13;
    y->X = M._21;
    y->Y = M._22;
    y->Z = M._23;
    z->X = M._31;
    z->Y = M._32;
    z->Z = M._33;
}

static float theDot(FVector3D v1, FVector3D v2) {
    return v1.X * v2.X + v1.Y * v2.Y + v1.Z * v2.Z;
}

static FVector3D minusTheVector(FVector3D first, FVector3D second) {
    FVector3D ret;
    ret.X = first.X - second.X;
    ret.Y = first.Y - second.Y;
    ret.Z = first.Z - second.Z;
    return ret;
}

static FVector2D worldToScreen(FVector3D worldLocation, FMinimalViewInfo POV, FVector2D Scree){
    FVector2D Screenlocation;
    FVector3D vAxisX, vAxisY, vAxisZ;
    getTheAxes(POV.Rotation, &vAxisX, &vAxisY, &vAxisZ);
    FVector3D vDelta = minusTheVector(worldLocation, POV.Location);
    FVector3D vTransformed;
    vTransformed.X = theDot(vDelta, vAxisY);
    vTransformed.Y = theDot(vDelta, vAxisZ);
    vTransformed.Z = theDot(vDelta, vAxisX);
    if (vTransformed.Z < 1.0f) {
        vTransformed.Z = 1.0f;
    }
    float FOV = POV.FOV;
    float ScreenCenterX = Scree.X / 2;
    float ScreenCenterY = Scree.Y / 2;
    float BonesX = ScreenCenterX + vTransformed.X * (ScreenCenterX / tanf(FOV * (float)M_PI / 360.f)) / vTransformed.Z;
    float BonesY = ScreenCenterY - vTransformed.Y * (ScreenCenterX / tanf(FOV * (float)M_PI / 360.f)) / vTransformed.Z;
    Screenlocation.X = BonesX;
    Screenlocation.Y = BonesY;
    return Screenlocation;
}

//static FVector3D worldToScreen3D(FVector3D worldLocation, FMinimalViewInfo POV, FVector2D Screen) {
//    FVector3D result;
//    FVector3D vAxisX, vAxisY, vAxisZ;
//    getTheAxes(POV.Rotation, &vAxisX, &vAxisY, &vAxisZ);
//    FVector3D vDelta = minusTheVector(worldLocation, POV.Location);
//    float vTransformedX = theDot(vDelta, vAxisY);
//    float vTransformedY = theDot(vDelta, vAxisZ);
//    float vTransformedZ = theDot(vDelta, vAxisX);
//    if (vTransformedZ < 0.1f) {
//        result.X = -1000;
//        result.Y = -1000;
//        result.Z = vTransformedZ;
//        return result;
//    }
//    float FOV = POV.FOV;
//    float ScreenCenterX = Screen.X / 2;
//    float ScreenCenterY = Screen.Y / 2;
//    result.X = ScreenCenterX + vTransformedX * (ScreenCenterX / tanf(FOV * (float)M_PI / 360.f)) / vTransformedZ;
//    result.Y = ScreenCenterY - vTransformedY * (ScreenCenterX / tanf(FOV * (float)M_PI / 360.f)) / vTransformedZ;
//    result.Z = vTransformedZ;
//    return result;
//}

static FVectorRect worldToScreenForRect(FVector3D worldLocation, FMinimalViewInfo POV, FVector2D Scree) {
    FVectorRect rect;
    FVector3D Pos2 = worldLocation;
    Pos2.Z += 90.f;
    FVector2D CalcPos = worldToScreen(worldLocation, POV, Scree);
    FVector2D CalcPos2 = worldToScreen(Pos2, POV, Scree);
    rect.H = CalcPos.Y - CalcPos2.Y;
    rect.W = rect.H / 2.5;
    rect.X = CalcPos.X - rect.W;
    rect.Y = CalcPos2.Y;
    rect.W = rect.W * 2;
    rect.H = rect.H * 2;
    return rect;
}

static float getDistance(FVector3D a, FVector3D b) {
    FVector3D ret;
    ret.X = a.X - b.X;
    ret.Y = a.Y - b.Y;
    ret.Z = a.Z - b.Z;
    return sqrt(ret.X * ret.X + ret.Y * ret.Y + ret.Z * ret.Z);
}

static D3DXMATRIX matrixMultiplication(D3DXMATRIX M1, D3DXMATRIX M2) {
    D3DXMATRIX ret;
    ret._11 = M1._11 * M2._11 + M1._12 * M2._21 + M1._13 * M2._31 + M1._14 * M2._41;
    ret._12 = M1._11 * M2._12 + M1._12 * M2._22 + M1._13 * M2._32 + M1._14 * M2._42;
    ret._13 = M1._11 * M2._13 + M1._12 * M2._23 + M1._13 * M2._33 + M1._14 * M2._43;
    ret._14 = M1._11 * M2._14 + M1._12 * M2._24 + M1._13 * M2._34 + M1._14 * M2._44;
    ret._21 = M1._21 * M2._11 + M1._22 * M2._21 + M1._23 * M2._31 + M1._24 * M2._41;
    ret._22 = M1._21 * M2._12 + M1._22 * M2._22 + M1._23 * M2._32 + M1._24 * M2._42;
    ret._23 = M1._21 * M2._13 + M1._22 * M2._23 + M1._23 * M2._33 + M1._24 * M2._43;
    ret._24 = M1._21 * M2._14 + M1._22 * M2._24 + M1._23 * M2._34 + M1._24 * M2._44;
    ret._31 = M1._31 * M2._11 + M1._32 * M2._21 + M1._33 * M2._31 + M1._34 * M2._41;
    ret._32 = M1._31 * M2._12 + M1._32 * M2._22 + M1._33 * M2._32 + M1._34 * M2._42;
    ret._33 = M1._31 * M2._13 + M1._32 * M2._23 + M1._33 * M2._33 + M1._34 * M2._43;
    ret._34 = M1._31 * M2._14 + M1._32 * M2._24 + M1._33 * M2._34 + M1._34 * M2._44;
    ret._41 = M1._41 * M2._11 + M1._42 * M2._21 + M1._43 * M2._31 + M1._44 * M2._41;
    ret._42 = M1._41 * M2._12 + M1._42 * M2._22 + M1._43 * M2._32 + M1._44 * M2._42;
    ret._43 = M1._41 * M2._13 + M1._42 * M2._23 + M1._43 * M2._33 + M1._44 * M2._43;
    ret._44 = M1._41 * M2._14 + M1._42 * M2._24 + M1._43 * M2._34 + M1._44 * M2._44;
    return ret;
}

static D3DXMATRIX toMatrixWithScale(FVector4D rotation, FVector3D translation, FVector3D scale3D) {
    D3DXMATRIX ret{};
    float x2, y2, z2, xx2, yy2, zz2, yz2, wx2, xy2, wz2, xz2, wy2 = 0.f;
    ret._41 = translation.X;
    ret._42 = translation.Y;
    ret._43 = translation.Z;
    x2 = rotation.X * 2;
    y2 = rotation.Y * 2;
    z2 = rotation.Z * 2;
    xx2 = rotation.X * x2;
    yy2 = rotation.Y * y2;
    zz2 = rotation.Z * z2;
    ret._11 = (1 - (yy2 + zz2)) * scale3D.X;
    ret._22 = (1 - (xx2 + zz2)) * scale3D.Y;
    ret._33 = (1 - (xx2 + yy2)) * scale3D.Z;
    yz2 = rotation.Y * z2;
    wx2 = rotation.W * x2;
    ret._32 = (yz2 - wx2) * scale3D.Z;
    ret._23 = (yz2 + wx2) * scale3D.Y;
    xy2 = rotation.X * y2;
    wz2 = rotation.W * z2;
    ret._21 = (xy2 - wz2) * scale3D.Y;
    ret._12 = (xy2 + wz2) * scale3D.X;
    xz2 = rotation.X * z2;
    wy2 = rotation.W * y2;
    ret._31 = (xz2 + wy2) * scale3D.Z;
    ret._13 = (xz2 - wy2) * scale3D.X;
    ret._14 = 0.f;
    ret._24 = 0.f;
    ret._34 = 0.f;
    ret._44 = 1.f;
    return ret;
}



struct FMatrix {
    float Matrix[4][4];

    float *operator[](int index) {
        return Matrix[index];
    }

    const float *operator[](int index) const {
        return Matrix[index];
    }
};


static FMatrix RotatorToMatrix(FRotator rotation) {
    float radPitch = rotation.Pitch * ((float) M_PI / 180.0f);
    float radYaw = rotation.Yaw * ((float) M_PI / 180.0f);
    float radRoll = rotation.Roll * ((float) M_PI / 180.0f);
    
    float SP = sinf(radPitch);
    float CP = cosf(radPitch);
    float SY = sinf(radYaw);
    float CY = cosf(radYaw);
    float SR = sinf(radRoll);
    float CR = cosf(radRoll);
    
    FMatrix matrix;
    
    matrix[0][0] = (CP * CY);
    matrix[0][1] = (CP * SY);
    matrix[0][2] = (SP);
    matrix[0][3] = 0;
    
    matrix[1][0] = (SR * SP * CY - CR * SY);
    matrix[1][1] = (SR * SP * SY + CR * CY);
    matrix[1][2] = (-SR * CP);
    matrix[1][3] = 0;
    
    matrix[2][0] = (-(CR * SP * CY + SR * SY));
    matrix[2][1] = (CY * SR - CR * SP * SY);
    matrix[2][2] = (CR * CP);
    matrix[2][3] = 0;
    
    matrix[3][0] = 0;
    matrix[3][1] = 0;
    matrix[3][2] = 0;
    matrix[3][3] = 1;
    
    return matrix;
}


static D3DXMATRIX QuatToMatrix(const FVector4D& rot, const FVector4D& trans, const FVector4D& scale) {
    D3DXMATRIX m;
    float x2 = rot.X * 2, y2 = rot.Y * 2, z2 = rot.Z * 2;
    float xx2 = rot.X * x2, yy2 = rot.Y * y2, zz2 = rot.Z * z2;
    float xy2 = rot.X * y2, xz2 = rot.X * z2, yz2 = rot.Y * z2;
    float wx2 = rot.W * x2, wy2 = rot.W * y2, wz2 = rot.W * z2;

    m._11 = (1.0f - (yy2 + zz2)) * scale.X;
    m._12 = (xy2 + wz2) * scale.X;
    m._13 = (xz2 - wy2) * scale.X;
    m._14 = 0.0f;

    m._21 = (xy2 - wz2) * scale.Y;
    m._22 = (1.0f - (xx2 + zz2)) * scale.Y;
    m._23 = (yz2 + wx2) * scale.Y;
    m._24 = 0.0f;

    m._31 = (xz2 + wy2) * scale.Z;
    m._32 = (yz2 - wx2) * scale.Z;
    m._33 = (1.0f - (xx2 + yy2)) * scale.Z;
    m._34 = 0.0f;

    m._41 = trans.X;
    m._42 = trans.Y;
    m._43 = trans.Z;
    m._44 = 1.0f;

    return m;
}

static void ReadTransform(uint64_t addr, FVector4D& rot, FVector4D& trans, FVector4D& scale) {
    rot.X   = Read<float>(addr);
    rot.Y   = Read<float>(addr + 4);
    rot.Z   = Read<float>(addr + 8);
    rot.W   = Read<float>(addr + 12);

    trans.X = Read<float>(addr + 16);
    trans.Y = Read<float>(addr + 20);
    trans.Z = Read<float>(addr + 24);
    trans.W = Read<float>(addr + 28);

    scale.X = Read<float>(addr + 32);
    scale.Y = Read<float>(addr + 36);
    scale.Z = Read<float>(addr + 40);
    scale.W = Read<float>(addr + 44);
}

static float Dot(FVector3D lhs, FVector3D rhs) {
    return (((lhs.X * rhs.X) + (lhs.Y * rhs.Y)) + (lhs.Z * rhs.Z));
}


static FVector2D WorldToScreen(FVector3D worldLocation, FMinimalViewInfo camViewInfo, int width, int height) {
    const float screenCenterX = width * 0.5f;
    const float screenCenterY = height * 0.5f;
    float fov = camViewInfo.FOV;
    if (!std::isfinite(fov) || fov < 5.0f || fov > 170.0f) {
        fov = 90.0f;
    }
    const float tanFov = tanf(fov * ((float)M_PI / 360.0f));
    if (!std::isfinite(tanFov) || fabsf(tanFov) < 0.0001f) {
        return FVector2D(-9999.0f, -9999.0f);
    }

    const FMatrix tempMatrix = RotatorToMatrix(camViewInfo.Rotation);
    const FVector3D vAxisX(tempMatrix[0][0], tempMatrix[0][1], tempMatrix[0][2]);
    const FVector3D vAxisY(tempMatrix[1][0], tempMatrix[1][1], tempMatrix[1][2]);
    const FVector3D vAxisZ(tempMatrix[2][0], tempMatrix[2][1], tempMatrix[2][2]);
    const FVector3D vDelta = worldLocation - camViewInfo.Location;

    const float transformedX = Dot(vDelta, vAxisY);
    const float transformedY = Dot(vDelta, vAxisZ);
    float transformedZ = Dot(vDelta, vAxisX);
    if (transformedZ < 1.0f) {
        transformedZ = 1.0f;
    }

    return FVector2D(screenCenterX + transformedX * (screenCenterX / tanFov) / transformedZ,
                     screenCenterY - transformedY * (screenCenterX / tanFov) / transformedZ);
}

static void BoxConversion(FVector3D worldLocation, FVectorRect *rect, FMinimalViewInfo camViewInfo, FVector2D CanvasSize) {
    FVector3D worldLocation2 = worldLocation;
    worldLocation2.Z += 90.f;
    
    FVector2D calculate = WorldToScreen(worldLocation, camViewInfo, CanvasSize.X, CanvasSize.Y);
    FVector2D calculate2 = WorldToScreen(worldLocation2, camViewInfo, CanvasSize.X, CanvasSize.Y);
    
    rect->H = calculate.Y - calculate2.Y;
    rect->W = rect->H / 2.5;
    rect->X = calculate.X - rect->W;
    rect->Y = calculate2.Y;
    rect->W = rect->W * 2;
    rect->H = rect->H * 2;
}


static bool isScreenVisible(FVector2D LocationScreen, FVector2D CanvasSize) {
    if (LocationScreen.X > 0 && LocationScreen.X < CanvasSize.X &&
        LocationScreen.Y > 0 && LocationScreen.Y < CanvasSize.Y) return true;
    else return false;
}




#endif /* GameType_h */
